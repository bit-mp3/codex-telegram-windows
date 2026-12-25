"""Headless Claude Code / Gemini CLI sessions explicitly started by the paired user."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import uuid

NAMES = {"claude": "Claude Code", "gemini": "Gemini CLI"}
HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)
SESSION = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_-]{0,127}")
TTL = 3600


def command(source):
    if source not in NAMES:
        return None
    if sys.platform != "win32":
        exe = shutil.which(source)
        return [exe] if exe and Path(exe).is_absolute() else None
    # Never invoke a shell or put the prompt on a command line. npm on Windows
    # supplies .cmd shims, so invoke the installed Node entry point directly.
    exe = shutil.which(source + ".exe")
    if exe:
        return [exe]
    shim = shutil.which(source + ".cmd")
    node = shutil.which("node.exe")
    if shim and node:
        entry = {"gemini": "@google/gemini-cli/dist/index.js",
                 "claude": "@anthropic-ai/claude-code/cli.js"}[source]
        script = Path(shim).parent / "node_modules" / entry
        if script.is_file():
            return [node, str(script)]
    return None


def arguments(source, session):
    if session and not SESSION.fullmatch(session):
        raise ValueError("Invalid session identifier")
    if source == "claude":
        args = ["-p", "--output-format", "json", "--permission-mode", "dontAsk",
                "--tools", "", "--disallowedTools", "mcp__*"]
    else:
        args = ["--prompt", "Respond to the user request supplied on stdin.",
                "--output-format", "stream-json", "--approval-mode", "plan"]
    if session:
        args.extend(["--resume", session])
    return args


def parse_result(source, output):
    if source == "claude":
        row = json.loads(output)
        if row.get("is_error"):
            raise ValueError("Error response")
        sid, body = row["session_id"], row["result"]
    else:
        sid, body, ok = None, "", False
        for line in output.splitlines():
            if not line.startswith("{"):
                continue
            row = json.loads(line)
            if row.get("type") == "init":
                sid = row.get("session_id")
            if row.get("type") == "message" and row.get("role") == "assistant":
                body += row.get("content", "")
            if row.get("type") == "result":
                ok = row.get("status") == "success"
        if not ok:
            raise ValueError("Incomplete response")
    if not SESSION.fullmatch(sid or "") or not isinstance(body, str) or not body.strip():
        raise ValueError("Invalid response")
    return sid, body


def save(path, data):
    tmp = path.with_suffix("." + uuid.uuid4().hex + ".tmp")
    tmp.write_text(json.dumps(data), encoding="utf-8")
    tmp.replace(path)


def load(path):
    return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}


def handle_provider(request, jobs, brief):
    source = request.get("source")
    if source not in NAMES:
        return {"status": "invalid"}
    base = jobs.parent / "providers" / source
    action = request.get("action")
    thread = request.get("thread") or ""
    if thread and not re.fullmatch(source + r"/[0-9a-f]{32}", thread):
        return {"status": "hook"}
    if not thread and action in ("stop", "status"):
        thread = load(base / "latest.json").get("thread", "")
        if not re.fullmatch(source + r"/[0-9a-f]{32}", thread):
            return {"status": "idle"}
    message = str(request.get("message", ""))
    if not re.fullmatch(r"[1-9][0-9]{0,19}", message):
        return {"status": "invalid"}
    uid = thread.split("/")[1] if thread else hashlib.sha256(message.encode()).hexdigest()[:32]
    thread = source + "/" + uid
    folder = base / uid
    status = load(folder / "state.json")
    active = status.get("status") == "running" and time.time() - status["at"] < TTL + 60
    if action == "status":
        return {"status": "running" if active else "idle"}
    if action == "stop":
        if active:
            (folder / status["message"] / "stop").touch()
        return {"status": "stopping" if active else "idle"}
    if active:
        return {"status": "busy"}
    prompt = request.get("prompt")
    if action != "send" or not isinstance(prompt, str) or not 1 <= len(prompt.strip()) <= 4096:
        return {"status": "invalid"}
    if not command(source):
        return {"status": "missing"}
    job = folder / message
    try:
        job.mkdir(parents=True)
    except FileExistsError:
        return {"status": "duplicate"}
    state = {"thread": thread, "message": message, "status": "running", "at": time.time(),
             "session": status.get("session"), "title": NAMES[source] + " · " + uid[:8]}
    save(folder / "state.json", state)
    try:
        worker = subprocess.Popen([sys.executable, "-B", str(Path(__file__).resolve()), "--run", str(job)],
                                  creationflags=HIDDEN, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL)
        with worker.stdin:
            worker.stdin.write(prompt.encode("utf-8"))
    except OSError:
        save(folder / "state.json", dict(state, status="failed"))
        return {"status": "failed"}
    save(base / "latest.json", {"thread": thread})
    return {"status": "accepted", "thread": thread}


def execute(run, prompt, stop):
    deadline = time.monotonic() + TTL
    try:
        while True:
            if stop.exists() or time.monotonic() >= deadline:
                run.kill()
                run.wait()
                return None
            try:
                output, _ = run.communicate(input=prompt, timeout=1)
                if run.returncode:
                    raise ValueError("CLI error")
                return output.decode("utf-8")
            except subprocess.TimeoutExpired:
                prompt = None
    finally:
        if run.poll() is None:
            run.kill()
            run.wait()


def run_worker(job):
    from codex_bridge import JOBS, brief_result, topic_root
    folder = job.parent
    source = folder.parent.name
    if (source not in NAMES or not re.fullmatch(r"[0-9a-f]{32}", folder.name)
            or not re.fullmatch(r"[1-9][0-9]{0,19}", job.name)
            or job.resolve() != JOBS.parent / "providers" / source / folder.name / job.name):
        return
    state = load(folder / "state.json")
    if state.get("message") != job.name or state.get("status") != "running":
        return
    outcome, summary = "failed", ""
    try:
        work = topic_root() / source / folder.name
        work.mkdir(parents=True, exist_ok=True)
        args = command(source) + arguments(source, state["session"])
        env = dict(os.environ, CODEX_TELEGRAM_PROVIDER_JOB="1")
        prompt = sys.stdin.buffer.read(16385)
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, cwd=work, creationflags=HIDDEN, env=env) as run:
            output = execute(run, prompt, job / "stop")
        if output is None:
            outcome = "stopped"
        else:
            state["session"], text = parse_result(source, output)
            summary = brief_result(text[:16000])
            outcome = "done"
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        pass
    now = time.time()
    save(job / "result.json", {"id": state["thread"], "key": "provider/" + state["thread"] + "/" + job.name,
                              "title": state["title"], "at": now, "failed": outcome != "done",
                              "summary": summary})
    save(folder / "state.json", dict(state, status=outcome, at=now))


def provider_events(jobs, since, render):
    events = []
    for path in (jobs.parent / "providers").glob("*/*/*/result.json"):
        try:
            if path.stat().st_mtime < since or path.is_symlink() or path.stat().st_size > 16384:
                continue
            data = load(path)
            if data["at"] < since or not re.fullmatch(r"(claude|gemini)/[0-9a-f]{32}", data["id"]):
                continue
            events.append(dict(id=data["id"], key=data["key"], at=data["at"], title=data["title"],
                               failed=bool(data["failed"]), external=False, **render(data["summary"])))
        except (OSError, ValueError, TypeError, KeyError):
            continue
    return events


if __name__ == "__main__" and len(sys.argv) == 3 and sys.argv[1] == "--run":
    run_worker(Path(sys.argv[2]))
