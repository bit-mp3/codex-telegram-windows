"""Per-conversation queue. All scheduling uses the Windows owner's clock."""
import re
import sqlite3
import task_control
import time
from datetime import datetime
from contextlib import closing


def connect(b):
    b.JOBS.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(b.JOBS.parent / "schedule.sqlite", timeout=2, isolation_level=None)
    db.execute("PRAGMA secure_delete=ON")
    db.execute("""CREATE TABLE IF NOT EXISTS tasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT, thread TEXT, job TEXT UNIQUE,
        due REAL, text TEXT, started REAL DEFAULT 0)""")
    return db


def due_time(value, now):
    if not value:
        return int(now)
    if re.fullmatch(r"\d{1,5}[mh]", value):
        target = now + int(value[:-1]) * (60 if value[-1] == "m" else 3600)
    else:
        target = datetime.strptime(value, "%Y-%m-%d %H:%M").timestamp()
    if not now < target <= now + 366 * 86400:
        raise ValueError
    return int(target)


def command(req, b, *, single=False):
    thread, action = req["thread"], req["action"]
    if not b.UUID.fullmatch(thread):
        return {"error": b.label("invalidId")}
    with closing(connect(b)) as db:
        if action == "dequeue":
            cursor = db.execute("DELETE FROM tasks WHERE thread=? AND id=? AND started=0", (thread, int(req["number"])))
            return {"removed": cursor.rowcount == 1}
        if action in ("queue", "later") and req.get("prompt"):
            job = str(req["message"])
            if not re.fullmatch(r"[1-9]\d{0,19}", job) or not b.session_path(thread):
                return {"error": b.label("noChat")}
            try:
                due = due_time(req.get("when", ""), time.time())
            except (ValueError, OverflowError, OSError):
                return {"error": b.label("scheduleHelp")}
            prompts = [req["prompt"]] if single else req["prompt"].split("\n---\n")
            if len(prompts) > 10 or any(not p.strip() or len(p) > 4096 for p in prompts):
                return {"error": b.label("invalidPrompt")}
            db.execute("BEGIN IMMEDIATE")
            if db.execute("SELECT COUNT(*) FROM tasks WHERE thread=?", (thread,)).fetchone()[0] + len(prompts) > 30:
                return {"error": b.label("invalidPrompt")}
            for i, prompt in enumerate(prompts):
                identifier = str(10**19 + int(b.hashlib.sha256(f"{job}:{i}".encode()).hexdigest()[:15], 16))
                db.execute("INSERT OR IGNORE INTO tasks(thread,job,due,text) VALUES(?,?,?,?)",
                           (thread, identifier, due, prompt if single else prompt.strip()))
            db.commit()
        return {"items": [dict(number=i, due=datetime.fromtimestamp(due).strftime("%d.%m %H:%M"),
                               started=bool(started), text=b.brief_result(text)[:75])
                          for i, due, started, text in db.execute(
                              "SELECT id,due,started,text FROM tasks WHERE thread=? ORDER BY due,id", (thread,))]}


def tick(b):
    if not (b.JOBS.parent / "schedule.sqlite").exists():
        return
    now = time.time()
    with closing(connect(b)) as db:
        db.execute("BEGIN IMMEDIATE")
        seen = set()
        for row in db.execute("SELECT id,thread,job,text,started FROM tasks WHERE due<=? ORDER BY started DESC,due,id", (now,)).fetchall():
            number, thread, job, prompt, started = row
            if thread in seen:
                continue
            seen.add(thread)
            folder = b.JOBS / job
            paused = task_control.pause_info(thread.lower(), b)
            if started:
                if paused and paused["reason"] == "interrupted" and not (folder / "finished").exists():
                    # The crashed job has no worker left to mark it finished.
                    db.execute("DELETE FROM tasks WHERE id=?", (number,))
                    continue
                if (folder / "finished").exists() or (folder / "failure.json").exists():
                    db.execute("DELETE FROM tasks WHERE id=?", (number,))
                continue
            if paused:
                continue
            if folder.exists():
                db.execute("UPDATE tasks SET started=? WHERE id=?", (now, number))
                continue
            # A completed turn may still be shutting down its app-server.
            # Do not consume the queue entry while its job lock is held.
            with task_control._exclusive(b.JOBS / (thread + ".lock")) as free:
                if not free:
                    continue
            result = b.resume(dict(op="resume", thread=thread, prompt=prompt, message=job, scheduled=True))
            if result.get("accepted"):
                db.execute("UPDATE tasks SET started=?,text='' WHERE id=?", (now, number))
                break
            if result.get("error") != b.label("wait"):
                folder.mkdir(parents=True, exist_ok=True)
                event = dict(id=thread, key=f"job/{job}", at=now, title=f"Codex #{number}", failed=True)
                (folder / "failure.json").write_text(b.json.dumps(event), encoding="utf-8")
                db.execute("DELETE FROM tasks WHERE id=?", (number,))
                break
        db.commit()


def comparison(thread, b):
    path = b.session_path(thread)
    info = b.metadata(path) if path else None
    if not info or info["id"] != thread:
        return {"keys": []}
    turns = []
    for row in b.records(path):
        event = row.get("payload") or {}
        turn = event.get("turn_id")
        if row.get("type") == "event_msg" and event.get("type") == "task_complete" and turn and b.UUID.fullmatch(turn):
            turns.append(turn)
    keys = []
    for turn in reversed(turns):
        if b.preview_path(info, turn, 1).is_file() and turn not in keys:
            keys.append(turn)
            if len(keys) == 2:
                break
    return {"keys": [thread + "/" + t for t in reversed(keys)]}
