"""Telegram task control. Only the worker holding a live Popen can stop it."""
import json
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


class _Tracking:
    def __init__(self, process, base):
        self.process = process
        self.base = base
        self.token = uuid.uuid4().hex
        self.stopped = False
        self.done = threading.Event()
        _write(base / "worker.json", {"token": self.token})
        threading.Thread(target=self._watch, daemon=True).start()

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
                _write(self.base / "finished.json", {"token": self.token})
            finally:
                self.done.set()


def track_process(process, thread, jobs):
    return _Tracking(process, _base(jobs, thread))


def run_tracked(thread, jobs, args, *, input, **options):
    with subprocess.Popen(args, stdin=subprocess.PIPE, **options) as process:
        tracking = track_process(process, thread, jobs)
        stdout, stderr = process.communicate(input)
        tracking.done.wait(1)
        return subprocess.CompletedProcess(args, 0 if tracking.stopped else process.returncode, stdout, stderr)


def was_stopped(thread, turn, jobs):
    if not turn or turn == "unknown":
        return False
    return _read(_base(jobs, thread) / "stopped.json").get("turn") == turn


def _stop(base, turn, bridge):
    token = _read(base / "worker.json").get("token")
    if not token or not turn or turn == "unknown" or _read(base / "finished.json").get("token") == token:
        return {"error": bridge.label("unavailable")}
    command = dict(token=token, turn=turn, until=time.time() + 3, nonce=uuid.uuid4().hex)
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


def handle_control(request, bridge):
    action = request.get("action")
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
    turn, last = _state(bridge, path)
    if was_stopped(thread, turn, bridge.JOBS):
        turn = None
    if action == "stop":
        if request.get("turn") and request["turn"] != turn:
            return {"error": bridge.label("unavailable")}
        return _stop(base, turn, bridge)
    if action == "archive":
        if turn:
            return {"error": bridge.label("wait")}
        result = _cli(bridge, "archive", thread)
        if result.get("ok"):
            _write(base / "archive.json", {"archived": True})
        return result
    if action not in ("add", "repeat"):
        return {"error": bridge.label("invalidPrompt")}
    prompt = last if action == "repeat" else request.get("prompt")
    if (not isinstance(prompt, str) or not prompt.strip() or len(prompt) > 4096
            or "\0" in prompt or (action == "repeat" and (
                prompt.startswith(("<", "# AGENTS.md", "Project handoff:"))
                or "Telegram attachments in order." in prompt))):
        return {"error": bridge.label("invalidPrompt")}
    if turn:
        if action == "repeat":
            return {"error": bridge.label("wait")}
        result = _cli(bridge, "queue", "--thread", thread, "--message=" + prompt)
        if result.get("ok"):
            result["queued"] = True
        return result
    result = bridge.resume(dict(op="resume", thread=thread, prompt=prompt, message=request["message"]))
    if result.get("accepted"):
        result["ok"] = True
    return result
