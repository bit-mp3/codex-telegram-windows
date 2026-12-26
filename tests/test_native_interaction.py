"""Offline integration for native prompts and steering without a live Telegram or Codex account."""
import json
import sys
import tempfile
import threading
import time
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as b
import native_interaction as n
import task_control as c

thread = "00000000-0000-0000-0000-000000000022"
turn = "turn-a"
base = {"threadId": thread, "turnId": turn, "itemId": "id"}
rx = []
private = {"owner": "123", "private": True}
q = dict(id="which", question="Choose", options=[{"label": "A"}, {"label": "B"}])


def query(method, **params):
    return {"id": 80, "method": method, "params": {**base, **params}}


def submit(card, choice, **kw):
    return n.handle(dict({**private, "nonce": card["nonce"], "thread": thread, "action": "answer",
                          "choice": choice}, **kw), jobs)["ok"]


with tempfile.TemporaryDirectory() as d:
    jobs = Path(d) / "jobs"
    options = dict(cwd=d, sandbox="workspace-write", config={}, approvalPolicy="never")
    s = n.Session(jobs, options, True)
    command = query(n.EXEC, cwd=d, command="example")
    s.open(command, thread, turn, rx.append)
    assert rx.pop()["result"] == {"decision": "decline"}
    assert not n.pending(jobs) and options["approvalPolicy"] == "never"
    s.open(query(n.QUESTION, questions=[dict(q, isSecret=True)]), thread, turn, rx.append)
    assert rx.pop()["result"] == {"answers": {}}
    s.open(query(n.QUESTION, questions=[q]), thread, "wrong", rx.append)
    assert rx.pop()["result"] == {"answers": {}}
    assert not n.handle(dict(private, action="on", private=False), jobs)["ok"]
    assert n.handle(dict(private, action="on"), jobs)["enabled"]
    opt = dict(options)
    s = n.Session(jobs, opt, True)
    assert opt["approvalPolicy"]["granular"]["rules"]
    assert not opt["approvalPolicy"]["granular"]["sandbox_approval"]
    for bad in (dict(approvalId="retry"), dict(networkApprovalContext={"host": "unknown"}),
                dict(command="secret=example"), dict(cwd=str(Path(d).parent)), dict(kind="stdin")):
        s.open(query(n.EXEC, **dict(command["params"], **bad)), thread, turn, rx.append)
        assert rx.pop()["result"]["decision"] == "decline"
    s.open(command, thread, turn, rx.append)
    card, = n.pending(jobs)
    assert not submit(card, "accept", owner="456")
    assert not submit(card, "accept", private=False)
    assert not submit(card, "acceptForSession")
    assert not submit(card, "text", text="accept")
    assert submit(card, "accept") and not submit(card, "accept")
    s.poll(rx.append)
    assert rx.pop()["result"] == {"decision": "accept"}
    change = {"id": "id", "type": "fileChange",
              "changes": [{"path": "demo.py", "kind": {"type": "update"}, "diff": "+1"}]}
    s.observe(query("item/started", item=change), thread, turn)
    s.open(query(n.PATCH, grantRoot=d), thread, turn, rx.append)
    assert rx.pop()["result"]["decision"] == "decline"
    s.open(query(n.PATCH), thread, turn, rx.append)
    card, = n.pending(jobs)
    assert "+1" in card["text"] and "demo.py" in card["text"]
    assert submit(card, "accept")
    assert not n.handle(dict(private, action="off"), jobs)["enabled"]
    s.next_poll = 0
    s.poll(rx.append)
    assert rx.pop()["result"]["decision"] == "decline"
    s.open(query(n.QUESTION, questions=[q]), thread, turn, rx.append)
    card, = n.pending(jobs)
    s.observe(query("serverRequest/resolved", requestId=80), thread, turn)
    assert not n.pending(jobs) and not submit(card, 0)
    s.open(query(n.QUESTION, questions=[q]), thread, turn, rx.append)
    assert n.TTL == 300
    with patch.object(n.time, "time", return_value=time.time() + 400):
        s.poll(rx.append)
        assert s.requests and n.pending(jobs)
    with patch.object(n.time, "time", return_value=time.time() + 3610):
        s.poll(rx.append)
        assert rx.pop()["result"]["answers"] == {}
    assert not n.pending(jobs)
    s.close()

    # Real subprocess and on-disk mailbox. turn/steer must continue while a form is pending.
    server = """
import json,sys
def send(**msg):
    print(json.dumps(msg),flush=True)
for inp in sys.stdin:
    r=json.loads(inp)
    if r.get("method")=="initialized": continue
    if r.get("method")=="initialize":
        send(id=r["id"],result={})
    elif r.get("method")=="thread/start":
        send(id=r["id"],result={"thread":{"id":"THREAD"}})
    elif r.get("method")=="turn/start":
        send(id=r["id"],result={"turn":{"id":"turn-a"}})
        send(id=87,method="item/tool/requestUserInput",params={
            "threadId":"THREAD","turnId":"turn-a","itemId":"Q",
            "questions":[dict(id="which",question="Choose",options=[{"label":"A"},{"label":"B"}]),
                         dict(id="other",question="Other?",options=None)]})
    elif r.get("method")=="turn/steer":
        assert r["params"]["threadId"]=="THREAD" and r["params"]["expectedTurnId"]=="turn-a"
        send(id=r["id"],result={"turnId":"turn-a"})
    elif r["id"]==87:
        assert r["result"]["answers"]=={"which":{"answers":["B"]},"other":{"answers":["free text"]}}
        send(method="turn/completed",params={"threadId":"THREAD","turn":{"id":"turn-a","status":"completed"}})
        break
    else:
        raise AssertionError()
""".replace("THREAD", thread)
    results = []
    with patch.object(b, "JOBS", jobs):
        worker = threading.Thread(target=lambda: results.append(
            b.interactive_job([sys.executable, "-c", server], options, "hello", None)), daemon=True)
        worker.start()
        deadline = time.monotonic() + 8
        events = [dict(question="request_user_input", id=thread, questionTurn=t) for t in (turn, "other")]
        while time.monotonic() < deadline and worker.is_alive():
            cards = n.pending(jobs, events)
            if cards:
                break
            time.sleep(.04)
        assert len(cards) == 2 and len(events) == 1 and events[0]["questionTurn"] == "other"
        ack = c._deliver_choice("steer", c._base(jobs, thread), thread, turn, "4242", "additional", b)
        assert ack.get("ok") and not ack["queued"]
        for card in cards:
            if card["qid"] == "which":
                assert not submit(card, 8)
                assert submit(card, 1)
            else:
                assert not submit(card, "text", text="/stop")
                assert submit(card, "text", text="free text")
        worker.join(timeout=10)
        assert results == [True] and not n.pending(jobs)
print("PASS native input, non-blocking steering, private consent, scoped approvals, revocation and expiry")
