"""Short, local Codex App Server operations. No arbitrary RPC from Telegram."""
from contextlib import contextmanager
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import threading
import time
import task_control as storage

HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)


@contextmanager
def server(exe, cwd, lifetime=12):
    with subprocess.Popen([exe, "app-server"], cwd=cwd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, creationflags=HIDDEN) as child:
        timer = threading.Timer(lifetime, child.kill)
        timer.daemon = True
        timer.start()
        serial = 0

        def send(body):
            child.stdin.write((json.dumps(body) + "\n").encode())
            child.stdin.flush()

        def call(method, params, wait_for=None):
            nonlocal serial
            serial += 1
            if method:
                send(dict(id=serial, method=method, params=params))
            for line in child.stdout:
                packet = json.loads(line)
                if "method" in packet and "id" in packet:
                    send({"id": packet["id"], "error": {"code": -32601, "message": "Unsupported"}})
                elif wait_for:
                    if wait_for(packet):
                        return packet
                elif packet.get("id") == serial:
                    if "error" in packet:
                        raise ValueError("RPC rejected")
                    return packet["result"]
            raise ValueError("RPC disconnected")

        try:
            call("initialize", {"clientInfo": {"name": "telegram_bridge", "version": "1.0"}})
            send({"method": "initialized", "params": {}})
            yield call
        finally:
            timer.cancel()
            try:
                child.stdin.close()
                child.wait(timeout=1)
            except (OSError, subprocess.TimeoutExpired):
                child.kill()


def title_for(text, fallback=""):
    title = " ".join(str(text or "").split())[:100]
    return fallback if not title or re.fullmatch(r"\d{10,}", title) else title


def turn_params(call, result, mode, candidate, prompt):
    params = {"threadId": candidate, "input": [{"type": "text", "text": prompt, "text_elements": []}]}
    if mode in ("plan", "default"):
        presets = call(21, "collaborationMode/list", {})["data"]
        if not any(item.get("mode") == mode for item in presets):
            raise ValueError("Unsupported collaboration mode")
        params["collaborationMode"] = {"mode": mode, "settings": {
            "model": result["model"], "reasoning_effort": result.get("reasoningEffort"),
            "developer_instructions": None}}
    return params


def plan(jobs, thread):
    return storage._read(storage._base(jobs, thread) / "mode.json").get("mode")


def summary_goal(result, bridge):
    goal = result.get("goal") or {}
    return {"ok": True, "status": goal.get("status", ""), "objective":
            bridge.redact_secrets(" ".join((goal.get("objective") or "").split()))[:1700]}


def handle(req, bridge):
    action = req.get("action") if req.get("op") != "rename_thread" else "rename"
    tid = req.get("thread", "")
    if not isinstance(tid, str) or not bridge.UUID.fullmatch(tid):
        return {"ok": False}
    base = storage._base(bridge.JOBS, tid)
    path = bridge.session_path(tid)
    info = bridge.metadata(path) if path else None
    if not info or info.get("id") != tid or not Path(info["cwd"]).is_dir():
        return {"ok": False}
    arg = str(req.get("argument") or "").strip()
    if action == "plan":
        if arg not in ("on", "off", ""):
            return {"ok": False}
        if arg:
            storage._write(base / "mode.json", {"mode": "plan" if arg == "on" else "default"})
        return {"ok": True, "active": plan(bridge.JOBS, tid) == "plan"}
    exe = bridge.find_codex()
    if not exe:
        return {"ok": False}
    params = {"threadId": tid}
    if action == "compact":
        key = str(req["message"])
        if not re.fullmatch("[1-9][0-9]{0,19}", key):
            return {"ok": False}
        folder = bridge.JOBS / ("compact-" + key)
        folder.mkdir(parents=True, exist_ok=False)
        subprocess.Popen([sys.executable, str(Path(__file__).resolve()), "--compact", str(folder), tid],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, creationflags=HIDDEN)
        return {"ok": True, "receipt": folder.name}
    with server(exe, info["cwd"]) as call:
        if action == "rename":
            title = title_for(req.get("title"))
            if not title:
                return {"ok": False}
            call("thread/name/set", dict(params, name=title))
            return {"ok": True, "title": title}
        if action == "fork":
            fork = call("thread/fork", dict(params, excludeTurns=True, sandbox="read-only",
                                            approvalPolicy="never"))["thread"]
            child = fork["id"]
            if not bridge.UUID.fullmatch(child) or child == tid:
                return {"ok": False}
            name = title_for(arg, "⑂ " + bridge.summary(info, bridge.titles())["title"][:90])
            try:
                call("thread/name/set", {"threadId": child, "name": name})
            except (OSError, ValueError):
                pass  # The fork already exists. Never run it twice on rename failure.
            return {"ok": True, "thread": child, "title": name}
        if action == "goal":
            if not arg:
                return summary_goal(call("thread/goal/get", params), bridge)
            if arg == "clear":
                call("thread/goal/clear", params)
                return {"ok": True, "cleared": True}
            if arg in ("pause", "resume"):
                params["status"] = "paused" if arg == "pause" else "active"
            elif len(arg) <= 1500:
                params["objective"] = arg
            else:
                return {"ok": False}
            return summary_goal(call("thread/goal/set", params), bridge)
    return {"ok": False}


def compact(folder, tid, bridge):
    ok = False
    try:
        info = bridge.metadata(bridge.session_path(tid))
        if info["id"] != tid:
            return
        with server(bridge.find_codex(), info["cwd"], 240) as call:
            thread = call("thread/resume", {"threadId": tid, "excludeTurns": True, "sandbox": "read-only",
                                            "approvalPolicy": "never"})["thread"]
            if thread["id"] != tid or thread.get("status", {}).get("type") == "active":
                return
            call("thread/compact/start", {"threadId": tid})
            packet = call(None, None, lambda p: p.get("params", {}).get("threadId") == tid
                          and (p.get("method") in ("thread/compacted", "turn/completed")
                               or (p.get("method") == "item/completed" and
                                   p["params"].get("item", {}).get("type") == "contextCompaction")))
            ok = packet.get("method") != "turn/completed" or packet["params"]["turn"]["status"] == "completed"
    finally:
        receipt(folder, tid, "compacted" if ok else "failed")


def receipt(folder, tid, status):
    if folder:
        try:
            storage._write(Path(folder) / "receipt.json", {"thread": tid, "status": status, "at": time.time()})
        except OSError:
            pass


def receipts(jobs, keys):
    result = []
    for key in list(keys or [])[:100]:
        if isinstance(key, str) and re.fullmatch(r"(?:compact-)?[1-9][0-9]{0,19}", key):
            record = storage._read(jobs / key / "receipt.json")
            if record.get("status") in ("started", "queued", "failed", "compacted"):
                result.append(dict(record, key=key))
    return result


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--compact":
        import codex_bridge
        folder = Path(sys.argv[2])
        if (re.fullmatch(r"compact-[1-9][0-9]{0,19}", folder.name) and folder.parent == codex_bridge.JOBS
                and codex_bridge.UUID.fullmatch(sys.argv[3])):
            compact(folder, sys.argv[3], codex_bridge)

def prompt_key(text):
    return hashlib.sha256(text.strip().replace("\r\n", "\n").encode("utf-8")).hexdigest()


def remember(jobs, thread, prompt):
    # Avoid echoing Telegram prompts on the Desktop -> Telegram path.
    if not prompt or not thread:
        return
    try:
        index = storage._base(jobs, thread) / "telegram-inputs.json"
        now = time.time()
        rows = {k: v for k, v in storage._read(index).items()
                if isinstance(v, (int, float)) and v > now - 86400}
        rows[prompt_key(prompt)] = now
        storage._write(index, rows)
    except (ValueError, OSError):
        pass


def desktop_prompts(bridge, path, thread, cursor, since):
    offsets = [(at, pos) for at, pos in cursor.get("inputs", []) if at >= since]
    if not offsets:
        return []
    known = storage._read(storage._base(bridge.JOBS, thread) / "telegram-inputs.json")
    items = []
    with path.open("rb") as stream:
        for at, pos in offsets:
            stream.seek(pos)
            try:
                row = json.loads(stream.readline(256000))
            except ValueError:
                continue
            event = row.get("payload") or {}
            text = event.get("message")
            if (row.get("type") != "event_msg" or event.get("type") != "user_message"
                    or bridge.timestamp(row.get("timestamp")) != at or not isinstance(text, str)):
                continue
            text = text.strip()
            if (not text or text.startswith(("<", "# AGENTS.md", "Briefly acknowledge receipt"))
                    or "Telegram attachments in order" in text or "telegram-read-" in text
                    or "The following JSON is historical context" in text or bridge.redact_secrets(text) != text):
                continue
            digest = prompt_key(text)
            if abs(at - known.get(digest, -1e12)) < 3600:
                continue
            key = f"mirror/{thread}/{at}/{digest[:16]}"
            items.append({"key": key, "at": at, "thread": thread,
                          "text": text if len(text) <= 1900 else text[:1898] + "…"})
    return items
