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
    assert command("steer")["notSent"]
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
            # A startup race must not mislabel a freshly attached worker as missing hooks.
            delayed = c._live_steer_worker
            probes = []
            def appearing(folder, turn):
                probes.append(turn)
                return delayed(folder, turn) if len(probes) > 1 else {}
            with ThreadPoolExecutor(max_workers=1) as pool, patch.object(c, "_live_steer_worker", appearing):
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
            # A timed-out envelope still present under the claim lock has not been submitted.
            with patch.object(c, "STEER_WAIT", 0.1):
                assert command("steer", "18")["notSent"] and not c.take_steer(tracker)
                assert command("after", "18")["queued"]
                with ThreadPoolExecutor(max_workers=1) as pool:
                    c.STEER_WAIT = 0.7
                    sent = pool.submit(command, "steer", "19")
                    for _ in range(40):
                        claimed = c.take_steer(tracker)
                        if claimed:
                            break
                        time.sleep(.01)
                    assert claimed and sent.result().get("unknown")
                    assert "error" in command("after","19")
        finally:
            process.terminate()
            tracker.done.wait(2)
    assert not c.delivery_choice(thread, "first", b.JOBS)["immediate"]
    # Exercise the actual line protocol, including an idle server awaiting steer.
    b.JOBS = root / "protocol-jobs"
    server = """
import sys, json, threading, os
timer=threading.Timer(12, lambda: os._exit(1))
timer.daemon=True
timer.start()
def emit(**packet):
    print(json.dumps(packet), flush=True)
for line in sys.stdin:
    r=json.loads(line)
    method=r["method"]
    if method=="initialized":
        continue
    if method=="turn/steer":
        p=r["params"]
        assert p["threadId"]=="THREAD" and p["expectedTurnId"]=="first"
        assert p["input"][0]["text"]==TEXT
        emit(id=r["id"],result=dict(turnId="first"))
        emit(method="turn/completed", params=dict(threadId="THREAD",turn=dict(id="first",status="completed")))
        break
    if r["id"]==2:
        assert method=="thread/resume"
    if r["id"]==3:
        assert method=="turn/start" and r["params"]["input"][0]["text"]=="start"
    emit(id=r["id"],result=dict(thread=dict(id="THREAD"),turn=dict(id="first")))
""".replace("THREAD",thread).replace("TEXT",repr(text))
    with ThreadPoolExecutor(max_workers=1) as pool:
        running = pool.submit(b.interactive_job, [sys.executable, "-c", server],
                              dict(threadId=thread, cwd=temp, config={}), "start", None)
        for _ in range(100):
            if command("add")["immediate"] or running.done():
                break
            time.sleep(.05)
        assert command("steer", "101").get("ok")
        assert "error" in command("steer", "101")
        assert running.result(timeout=10)
print("PASS active delivery, live app-server protocol, stale requests, one-shot ack, no implicit fallback")
