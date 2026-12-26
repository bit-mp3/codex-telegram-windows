"""Exercise worker ownership, pause recovery, stale buttons and queue gating."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as b
import task_control as c
import task_queue as q


thread = "00000000-0000-0000-0000-000000000001"


def action(name, **kwargs):
    return c.handle_control(dict(thread=thread, action=name, message="123", **kwargs), b)


with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    b.CODEX_HOME = root
    b.JOBS = root / "jobs"
    base = c._base(b.JOBS, thread)
    path = root / "sessions/2026/01/01" / ("rollout-" + thread + ".jsonl")
    path.parent.mkdir(parents=True)
    path.write_text(json.dumps(dict(type="session_meta", payload=dict(id=thread, cwd=temp))) + "\n")

    def event(kind, turn):
        with path.open("a") as out:
            out.write(json.dumps(dict(type="event_msg", payload=dict(
                type=kind, turn_id=turn, started_at=time.time()))) + "\n")

    event("task_started", "a")
    assert not action("paused")["items"]
    assert "error" in action("pause")
    with subprocess.Popen([sys.executable, "-c", "import time;time.sleep(10)"]) as process:
        tracker = c.track_process(process, thread, b.JOBS, recovery="early pause")
        tracker.bind_turn("a")
        assert "error" in action("pause", turn="other")
        assert not action("paused")["items"] and process.poll() is None
        assert action("pause", turn="a")["paused"] and tracker.done.wait(1)
        assert tracker.stopped and process.poll() is not None
    item, = action("paused")["items"]
    assert item["reason"] == "manual" and item["turn"] == "a"
    assert "error" in action("repeat")
    assert "error" in action("add", prompt="other")
    with patch.object(b, "resume") as start:
        q.command(dict(action="queue", thread=thread, message="115", prompt="waiting"), b)
        q.tick(b)
        assert not start.called
        assert "error" in action("resume", turn="stale") and not start.called
        start.return_value = {"error": "failed"}
        assert "error" in action("resume") and c.pause_info(thread, b)
        start.return_value = {"accepted": True}
        assert action("resume", turn="a")["ok"]
        assert start.call_args.args[0]["prompt"] == "early pause"
        assert start.call_args.args[0]["thread"] == thread and start.call_args.args[0]["_unpause"]
        assert c.pause_info(thread, b)["delivery"] == "pending"
        b.workspace.receipt(b.JOBS / "123", thread, "started")
        assert "error" in action("resume") and start.call_count == 2
        assert not action("paused")["items"]

    event("task_started", "b")
    c._write(base / "worker.json", dict(token="reboot", started=time.time(), turn="b"))
    with c._exclusive(base / "worker.lock") as free:
        assert free and not action("paused")["items"]
    assert action("paused")["items"][0]["reason"] == "interrupted"
    assert c.was_stopped(thread, "b", b.JOBS)
    event("task_complete", "b")
    assert not action("paused")["items"]
    event("task_started", "c")
    assert not action("paused")["items"]
    assert "error" in action("resume", turn="b")
    with subprocess.Popen([sys.executable, "-c", "raise SystemExit(2)"]) as process:
        tracker = c.track_process(process, thread, b.JOBS, turn="c")
        assert tracker.done.wait(3)
    assert action("paused")["items"][0]["turn"] == "c"
    event("task_complete", "c")
    assert not action("paused")["items"]


    # A Desktop task has a rollout but is never associated with a bot worker.
    c._write(base / "worker.json", {})
    boot = time.time() - 1800
    before = time.time() - 60
    def desktop_event(kind, turn, at):
        from datetime import datetime, timezone
        stamp = datetime.fromtimestamp(at, timezone.utc).isoformat()
        with path.open("a") as out:
            out.write(json.dumps(dict(type="event_msg", timestamp=stamp, payload=dict(
                type=kind, turn_id=turn))) + "\n")
    desktop_event("task_started", "desktop", before)
    b.SCAN_CACHE = root / "scan.json"
    with patch.object(time, "time", return_value=before + 1):
        b.scan(boot, recovery_boot=boot)
        b.scan(boot, recovery_boot=boot + 1)
    assert not action("paused")["items"]
    b.scan(boot, recovery_boot=before + 30)
    item, = action("paused")["items"]
    assert item["reason"] == "interrupted" and item["turn"] == "desktop"
    assert c.was_stopped(thread, "desktop", b.JOBS)
    # A known process creation failure stays paused and a different message can retry.
    with patch.object(b, "find_codex", return_value="codex"), patch.object(subprocess, "Popen", side_effect=OSError):
        result = c.handle_control(dict(thread=thread, action="resume", turn="desktop", message="124"), b)
        assert "error" in result and c.pause_info(thread, b)
        assert c._read(b.JOBS / "124" / "receipt.json")["status"] == "failed"
    with patch.object(b, "resume", return_value={"accepted": True}) as start:
        q.tick(b)
        assert not start.called
        assert "error" in action("resume", turn="b")
        assert c.handle_control(dict(thread=thread, action="resume", turn="desktop", message="127"), b)["ok"]
        assert c.pause_info(thread, b)["delivery"] == "pending"
        (b.JOBS / "127").mkdir()
        with patch.object(time, "time", return_value=time.time() + 70):
            assert c.pause_info(thread, b)["delivery"] == "unknown"
            q.tick(b)
        b.workspace.receipt(b.JOBS / "127", thread, "queued")
        assert not c.pause_info(thread, b)
        assert "error" in action("resume", turn="desktop")
        assert start.call_count == 1
        assert "Do not repeat" in start.call_args.args[0]["prompt"]
    # A bridge crash between job creation and acknowledgement must never replay it.
    c._write(base / "resumed.json", {})
    def crashed(req):
        (b.JOBS / req["message"]).mkdir()
        raise OSError("bridge lost")
    with patch.object(b, "resume", side_effect=crashed) as start:
        try:
            c.handle_control(dict(thread=thread, action="resume", turn="desktop", message="126"), b)
        except OSError:
            pass
        assert action("paused")["items"][0]["delivery"] == "unknown"
        q.tick(b)
        assert "error" in c.handle_control(dict(thread=thread, action="resume", turn="desktop", message="125"), b)
        assert start.call_count == 1
    desktop_event("task_started", "later", time.time())
    assert "error" in action("resume", turn="desktop")
    b.scan(boot, recovery_boot=before + 30)
    desktop_event("task_complete", "later", time.time())
    with patch.object(time, "time", return_value=time.time()+100):
        b.scan(boot, recovery_boot=time.time() - 3)
    assert not action("paused")["items"]

print("PASS pause, resume, queue isolation, crash recovery, reboot and stale turns")
