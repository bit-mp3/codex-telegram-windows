"""No steering fallback, stale-turn rejection, exact deferred prompts, and positive ack."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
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


thread = "00000000-0000-0000-0000-000000000022"
text = "one\n---\ntwo"


def command(name, message="15", turn="first"):
    return c.handle_control(dict(thread=thread, action=name, message=message, turn=turn, prompt=text), b)


with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    b.CODEX_HOME = root
    b.JOBS = root / "jobs"
    base = c._base(b.JOBS, thread)
    path = root / "sessions/2026/01/01" / ("rollout-" + thread + ".jsonl")
    path.parent.mkdir(parents=True)
    path.write_text(json.dumps(dict(type="session_meta", payload=dict(id=thread, cwd=temp))) + "\n" +
                    json.dumps(dict(type="event_msg", payload=dict(type="task_started", turn_id="first"))) + "\n")
    assert not command("add")["immediate"]
    assert "error" in command("steer")
    assert command("after") == dict(ok=True, queued=True)
    assert "error" in command("after")
    assert "error" in command("after", "16", "stale")
    with closing(q.connect(b)) as db:
        assert db.execute("SELECT text FROM tasks").fetchall() == [(text,)]

    with subprocess.Popen([sys.executable, "-c", "import time;time.sleep(20)"]) as process:
        tracker = c.track_process(process, thread, b.JOBS, turn="first", steer=True)
        try:
            assert command("add")["immediate"]
            assert "error" in command("steer", "16", "stale")
            c._write(base / "steer.json", dict(token=tracker.token, nonce="expired",
                      prompt=text, turn="first", until=time.time()-1))
            assert c.take_steer(tracker) is None
            with ThreadPoolExecutor(max_workers=1) as pool:
                for job, success in [("16", True), ("17", False)]:
                    result = pool.submit(command, "steer", job)
                    for _ in range(50):
                        request = c.take_steer(tracker)
                        if request:
                            break
                        time.sleep(.025)
                    assert request and request["prompt"] == text and request["turn"] == "first"
                    assert not c.take_steer(tracker)
                    c.ack_steer(tracker, request, success)
                    assert bool(result.result().get("ok")) == success
                    assert "error" in command("after", job)
            with closing(q.connect(b)) as db:
                assert db.execute("SELECT text FROM tasks").fetchall() == [(text,)]
        finally:
            process.terminate()
            tracker.done.wait(2)
    assert not c.delivery_choice(thread, "first", b.JOBS)["immediate"]
print("PASS active delivery, live lease, stale requests, one-shot ack, no implicit fallback")
