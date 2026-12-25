"""Opt-in local completion hooks. No network, command execution or file attachments."""
import os
import hashlib
import json
from pathlib import Path
import sys
import time
import uuid

SOURCES = {"claude": ("Stop", "last_assistant_message", "Claude Code"),
           "gemini": ("AfterAgent", "prompt_response", "Gemini CLI"),
           "custom": (None, "result", "App")}


def record(root, source, data):
    if os.environ.get("CODEX_TELEGRAM_PROVIDER_JOB") == "1":
        return
    from codex_bridge import brief_result
    kind, field, name = SOURCES[source]
    if kind and data.get("hook_event_name") != kind:
        return
    session, message = data.get("session_id"), data.get(field)
    if not all(isinstance(s, str) and s.strip() for s in (session, message)):
        return
    title = data.get("title") if source == "custom" else Path(str(data.get("cwd", ""))).name
    title = brief_result(" ".join(str(title or "").split()))[:75]
    key = hashlib.sha256(session.encode()).hexdigest()
    item = dict(source=source, session=key, title=f"{name} · {title or key[:8]} · {key[:5]}",
                at=time.time(), text=brief_result(message[:16000]))
    folder = root / "assistant-events" / str(int(item["at"] // 86400))
    folder.mkdir(parents=True, exist_ok=True)
    temp = folder / (uuid.uuid4().hex + ".tmp")
    temp.write_text(json.dumps(item, ensure_ascii=False), encoding="utf-8")
    temp.replace(temp.with_suffix(".json"))


def collect_events(root, since, render):
    now = time.time()
    events = []
    for day in range(int(max(since, now - 604800) // 86400), int(now // 86400) + 1):
        for path in (root / "assistant-events" / str(day)).glob("*.json"):
            try:
                if path.is_symlink() or path.stat().st_size > 16384:
                    continue
                item = json.loads(path.read_text(encoding="utf-8"))
                source, session, at = item["source"], item["session"], item["at"]
                if source not in SOURCES or not since <= at <= now or len(session) != 64:
                    continue
                int(session, 16)
                events.append(dict(id=f"{source}/{session}", external=True, at=at,
                                   key=f"hook/{path.stem}", title=str(item["title"])[:110],
                                   **render(str(item["text"])[:600])))
            except (OSError, ValueError, TypeError, KeyError, RecursionError):
                continue
    return sorted(events, key=lambda e: e["at"])


if __name__ == "__main__":
    if os.name == "posix":
        os.umask(0o077)
    try:
        from codex_bridge import JOBS
        data = json.loads(sys.stdin.buffer.read(2_000_001).decode("utf-8-sig"))
        if isinstance(data, dict):
            record(JOBS.parent, sys.argv[1], data)
    except (OSError, ValueError, KeyError, IndexError, RecursionError):
        pass
    print("{}")
