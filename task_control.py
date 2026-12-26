"""Telegram task control. Only the worker holding a live Popen can stop it."""
import json
import os
from contextlib import contextmanager
import re
import subprocess
import threading
import time
import uuid


def _base(jobs, thread):
    if str(uuid.UUID(thread)) != thread:
        raise ValueError("Invalid thread")
    return jobs / "controls" / thread


def _read(path):
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
        return value if isinstance(value, dict) else {}
    except (OSError, ValueError):
        return {}


def _write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix("." + uuid.uuid4().hex + ".tmp")
    tmp.write_text(json.dumps(value), encoding="utf-8")
    tmp.replace(path)


def _models(bridge):
    cache = _read(bridge.CODEX_HOME / "models_cache.json")
    result = []
    for model in cache.get("models", []):
        slug = model.get("slug", "")
        if (model.get("visibility") != "list" or not model.get("supported_in_api")
                or not re.fullmatch(r"[a-z0-9][a-z0-9._-]{0,62}", slug)):
            continue
        efforts = [item["effort"] for item in model.get("supported_reasoning_levels") or []
                   if re.fullmatch(r"[a-z0-9_-]{1,24}", item.get("effort", ""))]
        default = model.get("default_reasoning_level")
        result.append(dict(id=slug, name=model.get("display_name") or slug,
                           efforts=efforts, default=default if default in efforts else ""))
    return result[:24]


def apply_model(args, thread, jobs):
    """Apply per-thread settings only to a new exec, preserving sandbox flags."""
    setting = _read(_base(jobs, thread) / "model.json")
    model, effort = setting.get("model", ""), setting.get("effort", "")
    if not re.fullmatch(r"[a-z0-9][a-z0-9._-]{0,62}", model) or args[1] != "exec":
        return args
    flags = ["-m", model]
    if re.fullmatch(r"[a-z0-9_-]{1,24}", effort):
        flags.extend(["-c", f'model_reasoning_effort="{effort}"'])
    return args[:2] + flags + args[2:]


@contextmanager
def _exclusive(path):
    """The OS releases this lock even when Windows or the worker crashes."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a+b") as handle:
        handle.seek(0)
        try:
            if os.name == "nt":
                import msvcrt
                msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            yield False
        else:
            yield True


class _Tracking:
    def __init__(self, process, base, turn=None, recovery=None, steer=False):
        self.process = process
        self.base = base
        self.token = uuid.uuid4().hex
        self.stopped = False
        self.done = threading.Event()
        self.lease = _exclusive(base / "worker.lock")
        if not self.lease.__enter__():
            self.lease.__exit__(None, None, None)
            self.done.set()
            return
        _write(base / "worker.json", dict(token=self.token, started=time.time(), turn=turn, steer=steer))
        if recovery:
            _write(base / "pending.json", {"token": self.token, "prompt": recovery})
        threading.Thread(target=self._watch, daemon=True).start()

    def bind_turn(self, turn):
        worker = _read(self.base / "worker.json")
        if turn and worker.get("token") == self.token and not worker.get("turn"):
            _write(self.base / "worker.json", dict(worker, turn=turn))

    def _watch(self):
        try:
            while self.process.poll() is None:
                request = _read(self.base / "stop.json")
                if request.get("token") == self.token and request.get("until", 0) > time.time():
                    # The owning worker uses its own process handle. Never look up
                    # a PID from Telegram, a file, or another user session.
                    if self.process.poll() is None:
                        self.stopped = True
                        self.process.terminate()
                        self.process.wait(timeout=4)
                        _write(self.base / "stopped.json", request)
                    return
                time.sleep(0.2)
        except (OSError, subprocess.TimeoutExpired):
            self.stopped = False
        finally:
            try:
                _write(self.base / "finished.json", dict(token=self.token, failed=bool(self.process.poll())))
                if self.process.poll() == 0 or (self.stopped and request.get("reason") == "stop"):
                    _write(self.base / "pending.json", {})
            finally:
                self.lease.__exit__(None, None, None)
                self.done.set()


def track_process(process, thread, jobs, turn=None, recovery=None, steer=False):
    return _Tracking(process, _base(jobs, thread), turn, recovery, steer)


def run_tracked(thread, jobs, args, *, input, **options):
    with subprocess.Popen(args, stdin=subprocess.PIPE, **options) as process:
        tracking = track_process(process, thread, jobs, recovery=input.decode("utf-8"))
        stdout, stderr = process.communicate(input)
        tracking.done.wait(1)
        return subprocess.CompletedProcess(args, 0 if tracking.stopped else process.returncode, stdout, stderr)


def was_stopped(thread, turn, jobs):
    if not turn or turn == "unknown":
        return False
    return _read(_base(jobs, thread) / "stopped.json").get("turn") == turn


def _stop(base, turn, bridge, pause=False):
    worker = _read(base / "worker.json")
    if worker.get("turn") and worker["turn"] != turn:
        return {"error": bridge.label("unavailable")}
    token = worker.get("token")
    if not token or not turn or turn == "unknown" or _read(base / "finished.json").get("token") == token:
        return {"error": bridge.label("unavailable")}
    command = dict(token=token, turn=turn, reason="manual" if pause else "stop", until=time.time() + 3, nonce=uuid.uuid4().hex)
    _write(base / "stop.json", command)
    for _ in range(40):
        if _read(base / "stopped.json").get("nonce") == command["nonce"]:
            return {"ok": True}
        time.sleep(0.1)
    return {"error": bridge.label("unavailable")}


def _state(bridge, path):
    turn, prompt = None, ""
    for row in bridge.records(path):
        item = row.get("payload") or {}
        if row.get("type") == "event_msg":
            kind = item.get("type")
            if kind == "task_started":
                turn = item.get("turn_id") or "unknown"
            elif kind in ("task_complete", "turn_aborted") and (
                    not item.get("turn_id") or item["turn_id"] == turn or turn == "unknown"):
                turn = None
            elif kind == "item_completed" and (item.get("item") or {}).get("type") == "UserMessage":
                prompt = "\n".join(part.get("text", "") for part in item["item"].get("content", [])
                                   if part.get("type") in ("text", "Text")).strip()
            elif kind == "user_message":
                prompt = item.get("message", "").strip()
        elif row.get("type") == "response_item" and item.get("role") == "user":
            text = "\n".join(part.get("text", "") for part in item.get("content", [])
                             if part.get("type") == "input_text").strip()
            if text and not text.startswith(("<", "# AGENTS.md")):
                prompt = text
    return turn, prompt


def _cli(bridge, *args):
    executable = bridge.find_codex()
    if not executable:
        return {"error": bridge.label("noCli")}
    result = subprocess.run([executable, *args], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, timeout=12,
                            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    return {"ok": True} if not result.returncode else {"error": bridge.label("workerError")}


def _latest(bridge, path):
    turn, started, end = None, 0, None
    for row in bridge.records(path):
        if row.get("type") != "event_msg":
            continue
        event = row.get("payload") or {}
        kind = event.get("type")
        if kind == "task_started":
            turn = event.get("turn_id")
            started = bridge.timestamp(row.get("timestamp")) or event.get("started_at", 0)
            end = None
        elif kind in ("task_complete", "turn_aborted") and (
                not event.get("turn_id") or event["turn_id"] == turn):
            end = kind
    return turn, started, end


def remember_active(bridge, entries, boot, now):
    """Only offer to recover work observed before a confirmed OS restart."""
    if not isinstance(boot, (int, float)) or not 0 < boot <= now:
        return
    file = bridge.JOBS / "observed-turns.json"
    previous = _read(file)
    active = {}
    for entry in entries:
        state = entry.get("activity") or {}
        thread = (state.get("thread") or {}).get("id")
        current = state.get("current") or {}
        turn, last = current.get("id"), current.get("last", 0)
        if (state.get("ended") or not thread or not bridge.UUID.fullmatch(thread)
                or thread != thread.lower() or not turn or turn == "unknown" or not last):
            continue
        if boot <= last <= now + 5:
            if now - last < 86400:
                active[thread] = turn
            continue
        if (previous.get("turns", {}).get(thread) != turn or not previous.get("boot")
                or previous["boot"] + 2 >= boot or previous["observed"] >= boot or last >= boot):
            continue
        base = _base(bridge.JOBS, thread)
        with _exclusive(base / "worker.lock") as free:
            if not free or was_stopped(thread, turn, bridge.JOBS):
                continue
            worker = _read(base / "worker.json")
            if worker.get("turn") == turn:
                continue  # Owned workers already have independent crash detection.
            path = bridge.session_path(thread)
            if not path:
                continue
            latest, started, end = _latest(bridge, path)
            if latest == turn and 0 < started < boot and not end:
                _write(base / "stopped.json", dict(token="desktop/" + turn, turn=turn,
                                                   reason="interrupted", desktop=True))
    if active != previous.get("turns"):
        _write(file, dict(boot=boot, observed=now, turns=active))


def pause_info(thread, bridge, path=None):
    """Report confirmed pauses only. Idle Desktop chats and long tools are not pauses."""
    base = _base(bridge.JOBS, thread)
    worker = _read(base / "worker.json")
    stopped = _read(base / "stopped.json")
    if stopped.get("desktop"):
        path = path or bridge.session_path(thread)
        if not path:
            return {}
        turn, _, end = _latest(bridge, path)
        if turn == stopped.get("turn") and not end:
            return _paused_state(base, bridge, stopped)
    if not worker.get("started"):
        return {}
    finished = _read(base / "finished.json")
    if stopped.get("token") != worker["token"]:
        if finished.get("token") == worker["token"] and not finished.get("failed"):
            return {}
        with _exclusive(base / "worker.lock") as free:
            if not free or _read(base / "worker.json") != worker:
                return {}
    elif stopped.get("reason") not in ("manual", "interrupted"):
        return {}
    path = path or bridge.session_path(thread)
    if not path:
        return {}
    turn, started, end = _latest(bridge, path)
    if not turn or turn == "unknown" or end == "task_complete":
        return {}
    if stopped.get("token") != worker["token"]:
        if worker.get("turn"):
            if turn != worker["turn"]:
                return {}
        elif not started or not worker["started"] - 3 <= started <= worker["started"] + 45:
            return {}
        # A later Desktop turn after an earlier crash must never be targeted.
        if started and finished.get("token") == worker["token"] and started > (base / "finished.json").stat().st_mtime:
            return {}
        with _exclusive(base / "worker.lock") as free:
            if not free or _read(base / "worker.json") != worker:
                return {}
            current = _read(base / "stopped.json")
            if current.get("token") == worker["token"]:
                return {}
            stopped = dict(token=worker["token"], turn=turn, reason="interrupted")
            _write(base / "stopped.json", stopped)
    if stopped.get("turn") != turn:
        return {}
    return _paused_state(base, bridge, stopped)


def _paused_state(base, bridge, stopped):
    state = dict(thread=base.name, turn=stopped["turn"], reason=stopped["reason"])
    resumed = _read(base / "resumed.json")
    if resumed.get("token") != stopped["token"]:
        return state
    folder = bridge.JOBS / resumed["message"]
    if resumed.get("intent") and not folder.exists():
        return state  # No job was reserved before the bridge exited.
    receipt = _read(folder / "receipt.json")
    status = receipt.get("status") if receipt.get("thread") == base.name else None
    if status in ("started", "queued"):
        return {}
    if status == "failed" or (folder / "failure.json").exists():
        state["delivery"] = "failed"
    elif not resumed.get("intent") and 0 <= time.time() - resumed.get("at", 0) < 60:
        state["delivery"] = "pending"
    else:
        # A reserved directory or a spawned process does not prove delivery.
        state["delivery"] = "unknown"
    return state


def _paused(bridge):
    items = []
    names = bridge.titles()
    for folder in (bridge.JOBS / "controls").glob("*"):
        thread = folder.name
        if not bridge.UUID.fullmatch(thread) or thread != thread.lower():
            continue
        state = pause_info(thread, bridge)
        if state:
            path = bridge.session_path(thread)
            info = bridge.metadata(path) if path else None
            if info and info["id"] == thread:
                state["title"] = bridge.summary(info, names)["title"]
                items.append(state)
    return dict(ok=True, items=items)


def _resume_paused(request, bridge, thread, path, base):
    with _exclusive(base / "resume.lock") as free:
        state = pause_info(thread, bridge, path) if free else {}
        if not state or (request.get("turn") and request["turn"] != state["turn"]):
            return {"error": bridge.label("unavailable")}
        if state.get("delivery") in ("pending", "unknown"):
            return {"error": bridge.label("ws_unknown")}
        stopped = _read(base / "stopped.json")
        message = str(request.get("message", ""))
        if not re.fullmatch(r"[1-9][0-9]{0,19}", message):
            return {"error": bridge.label("invalidId")}
        prompt = ("Continue the interrupted task in the user's language. Check existing work and "
                  "pending questions first. Do not repeat completed actions or assume any new permissions.")
        # A very early pause can precede the first persisted user message.
        pending = _read(base / "pending.json")
        if pending.get("token") == stopped["token"] and pending.get("prompt"):
            recorded = False
            for row in bridge.records(path):
                item = row.get("payload") or {}
                if row.get("type") == "event_msg" and item.get("type") == "task_started":
                    recorded = False
                elif item.get("type") == "user_message" or (item.get("item") or {}).get("type") == "UserMessage":
                    recorded = True
                elif row.get("type") == "response_item" and item.get("role") == "user":
                    if any(pending["prompt"].strip() in part.get("text", "") for part in item.get("content", [])):
                        recorded = True
                elif item.get("role") == "assistant" or item.get("type") in ("function_call", "custom_tool_call"):
                    recorded = True
            if not recorded:
                prompt = pending["prompt"]
        # Persist the intent before spawning. If the bridge crashes after creating
        # the job directory, a second click must not start another worker.
        receipt = base / "resumed.json"
        if (bridge.JOBS / message).exists():
            return {"error": bridge.label("duplicate")}
        _write(receipt, dict(token=stopped["token"], message=message, intent=True))
        result = bridge.resume(dict(op="resume", thread=thread, prompt=prompt, message=message, _unpause=True))
        if result.get("accepted"):
            _write(receipt, dict(token=stopped["token"], message=message, at=time.time()))
            result.update(ok=True, paused=False, turn=state["turn"])
        elif not result.get("launchFailed"):
            _write(receipt, {})
        return result


def _live_steer_worker(base, turn):
    if not turn or turn == "unknown":
        return {}
    worker = _read(base / "worker.json")
    if not worker.get("steer") or worker.get("turn") != turn or not worker.get("token"):
        return {}
    if _read(base / "finished.json").get("token") == worker["token"]:
        return {}
    with _exclusive(base / "worker.lock") as free:
        if free or _read(base / "worker.json") != worker:
            return {}
    return worker


def delivery_choice(thread, turn, jobs):
    base = _base(jobs, thread)
    choice = dict(chooseDelivery=True, thread=thread, turn=turn, immediate=bool(_live_steer_worker(base, turn)))
    if not choice["immediate"] and _desktop_ready(base, turn):
        choice.update(immediate=True, desktop=True)
    return choice


def _desktop_ready(base, turn):
    heartbeat = _read(base / "desktop.json")
    return (bool(turn) and turn != "unknown" and heartbeat.get("turn") == turn
            and 0 <= time.time() - heartbeat.get("at", 0) <= 900)


def take_steer(tracking):
    """Claim a request once, and remove its text before sending it to the app server."""
    if not tracking or tracking.done.is_set() or tracking.process.poll() is not None:
        return None
    base = tracking.base
    path = base / "steer.json"
    if not path.exists():
        return None
    with _exclusive(base / "steer-claim.lock") as free:
        if not free:
            return None
        packet = _read(path)
        if packet.get("token") != tracking.token:
            return None
        worker = _read(base / "worker.json")
        _write(path, {})
        if (worker.get("token") == tracking.token and worker.get("steer")
                and worker.get("turn") == packet.get("turn") and packet.get("turn")
                and packet.get("until", 0) > time.time() and packet.get("nonce")
                and isinstance(packet.get("prompt"), str) and packet["prompt"].strip()):
            return packet
    return None


def ack_steer(tracking, request, ok):
    if tracking.token != request.get("token") or request["until"] < time.time():
        return
    _write(tracking.base / "steer-result.json", dict(nonce=request["nonce"], ok=bool(ok)))


STEER_WAIT = 5


def _deliver_choice(action, base, thread, turn, message, prompt, bridge):
    # Serialize both buttons. A timeout is ambiguous and must never implicitly queue a second copy.
    error = {"error": bridge.label("unavailable")}
    with _exclusive(base / "delivery.lock") as free:
        if not free:
            return error
        receipts = base / "delivery-receipts.json"
        seen = _read(receipts)
        if message in seen:
            return error
        worker = _live_steer_worker(base, turn) if action == "steer" else {}
        desktop = action == "steer" and not worker
        if desktop and not _desktop_ready(base, turn):
            # No receipt or transport write yet. Keep both choices until the draft expires.
            status = bridge.hook_status({"thread": thread})
            if status.get("turn") != turn:
                return error
            # A turn can be visible in the rollout a little before worker.json.
            # Recheck the exact turn before suggesting a Desktop hook.
            for attempt in range(4):
                if attempt:
                    time.sleep(.1)
                worker = _live_steer_worker(base, turn)
                if worker or _desktop_ready(base, turn):
                    break
            else:
                return dict(error, notSent=True, state=status.get("state", "unknown"))
            desktop = not worker
        seen[message] = time.time()
        _write(receipts, {key: value for key, value in seen.items() if value > time.time() - 86400})
        if action == "after":
            import task_queue
            queued = task_queue.command(dict(action="queue", thread=thread, message=message, prompt=prompt),
                                        bridge, single=True)
            return queued if "error" in queued else {"ok": True, "queued": True}
        nonce = uuid.uuid4().hex
        if desktop:
            db = bridge.answer_store()
            try:
                db.execute("INSERT INTO additions VALUES (?,?,?,?,?)", (nonce, thread, turn, time.time(), prompt))
            finally:
                db.close()
            return dict(ok=True, pending=nonce)
        path = base / "steer.json"
        until = time.time() + STEER_WAIT
        _write(path, dict(token=worker["token"], turn=turn, nonce=nonce, until=until, prompt=prompt))
        while True:
            result = _read(base / "steer-result.json")
            if result.get("nonce") == nonce:
                return {"ok": True, "queued": False} if result.get("ok") else error
            if time.time() >= until:
                break
            time.sleep(0.08)
        # take_steer clears the envelope under this same lock before invoking
        # turn/steer. Retry only when we can atomically withdraw our own envelope.
        with _exclusive(base / "steer-claim.lock") as free:
            if free and _read(path).get("nonce") == nonce:
                _write(path, {})
                seen.pop(message, None)
                _write(receipts, {k: v for k, v in seen.items() if v > time.time() - 86400})
                return dict(error, notSent=True, state="unclaimed")
        return dict(error, unknown=True)


def handle_control(request, bridge):
    action = request.get("action")
    if action == "paused":
        return _paused(bridge)
    if action == "models":
        return {"ok": True, "models": _models(bridge)}
    thread = str(request.get("thread", "")).lower()
    if not bridge.UUID.fullmatch(thread):
        return {"error": bridge.label("invalidId")}
    base = _base(bridge.JOBS, thread)
    if action == "unarchive":
        if not _read(base / "archive.json").get("archived"):
            return {"error": bridge.label("noChat")}
        result = _cli(bridge, "unarchive", thread)
        if result.get("ok"):
            _write(base / "archive.json", {"archived": False})
        return result
    path = bridge.session_path(thread)
    info = bridge.metadata(path) if path else None
    if not info or info.get("id") != thread:
        return {"error": bridge.label("noChat")}
    if action == "setmodel":
        model = request.get("model")
        selected = next((m for m in _models(bridge) if m["id"] == model), None)
        if not selected:
            return {"error": bridge.label("invalidPrompt")}
        effort = request.get("effort") or selected["default"]
        if effort and effort not in selected["efforts"]:
            return {"error": bridge.label("invalidPrompt")}
        _write(base / "model.json", dict(model=model, effort=effort))
        return {"ok": True, "model": model, "effort": effort}
    if action == "resume":
        return _resume_paused(request, bridge, thread, path, base)
    if pause_info(thread, bridge, path):
        return {"error": bridge.label("wait")}
    turn, last = _state(bridge, path)
    if was_stopped(thread, turn, bridge.JOBS):
        turn = None
    if action in ("pause", "stop"):
        if request.get("turn") and request["turn"] != turn:
            return {"error": bridge.label("unavailable")}
        result = _stop(base, turn, bridge, pause=action == "pause")
        if result.get("ok") and action == "pause":
            result.update(paused=True, turn=turn)
        return result
    if action == "archive":
        if turn:
            return {"error": bridge.label("wait")}
        result = _cli(bridge, "archive", thread)
        if result.get("ok"):
            _write(base / "archive.json", {"archived": True})
        return result
    if action not in ("add", "repeat", "steer", "after"):
        return {"error": bridge.label("invalidPrompt")}
    prompt = last if action == "repeat" else request.get("prompt")
    if "uploads" in request:
        # Only the owning turn may use an existing upload. Recheck hashes and
        # reconstruct paths here, never from a Telegram callback or draft.
        if (action not in ("steer", "after") or not turn or request.get("turn") != turn
                or not isinstance(prompt, str) or len(prompt) > 4096):
            return {"error": bridge.label("invalidPrompt")}
        try:
            prompt = bridge.attachment_prompt(thread, request["uploads"], prompt)
        except (OSError, KeyError, TypeError, ValueError):
            return {"error": bridge.label("workerError")}
    if (not isinstance(prompt, str) or not prompt.strip() or len(prompt) > 4096
            or "\0" in prompt or (action == "repeat" and (
                prompt.startswith(("<", "# AGENTS.md", "Project handoff:"))
                or "Telegram attachments in order." in prompt))):
        return {"error": bridge.label("invalidPrompt")}
    if action in ("steer", "after"):
        message = str(request.get("message", ""))
        if not re.fullmatch(r"[1-9][0-9]{0,19}", message):
            return {"error": bridge.label("invalidId")}
        if not turn or request.get("turn") != turn:
            return {"error": bridge.label("unavailable")}
        return _deliver_choice(action, base, thread, turn, message, prompt, bridge)
    if turn:
        if action == "repeat":
            return {"error": bridge.label("wait")}
        return delivery_choice(thread, turn, bridge.JOBS)
    result = bridge.resume(dict(op="resume", thread=thread, prompt=prompt, message=request["message"]))
    if result.get("accepted"):
        result["ok"] = True
    return result
