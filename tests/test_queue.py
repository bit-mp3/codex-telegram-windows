from pathlib import Path
import tempfile
import sys
import time
from unittest.mock import patch
sys.path.insert(0, sys.argv[1])
import codex_bridge as b
import task_queue as q

uid = '12345678-1234-1234-1234-123456789abc'
with tempfile.TemporaryDirectory() as temp, patch.object(b, "JOBS", Path(temp)/"jobs"), \
        patch.object(b, "session_path", return_value=True), patch.object(b, "resume") as start:
    def command(action, prompt="", **kw):
        return q.command(dict(action=action, prompt=prompt, thread=uid, **kw), b)
    assert "error" in command("later","demo",message="111",when="2020-03-01 01:00")
    future = command("later","demo",message="111",when="1h")["items"][0]
    q.tick(b)
    assert not start.called
    assert command("dequeue",number=future["number"])["removed"]
    assert len(command("queue","one\n---\ntwo",message="112")["items"]) == 2
    assert len(command("queue","one\n---\ntwo",message="112")["items"]) == 2
    with q.task_control._exclusive(b.JOBS / (uid + ".lock")) as free:
        assert free
        q.tick(b)
        assert not start.called
    start.return_value = {"error":b.label("wait")}
    q.tick(b)
    start.return_value = {"accepted":True}
    q.tick(b)
    assert start.call_args.args[0]["prompt"] == "one"
    folder = b.JOBS / start.call_args.args[0]["message"]
    folder.mkdir(parents=True)
    q.tick(b)
    assert start.call_count == 2
    (folder/"finished").touch()
    q.tick(b)
    q.tick(b)
    assert start.call_args.args[0]["prompt"] == "two"
    assert not command("dequeue",number=command("queue")["items"][0]["number"])["removed"]
print("PASS durable queue, order, future schedule, cancel, busy, duplicate")
