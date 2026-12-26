"""A Telegram choice can arrive after Codex returns from an async question."""
import json
from pathlib import Path
import sys
import tempfile
from datetime import datetime, timezone
from unittest.mock import patch
sys.path.insert(0,sys.argv[1])
import codex_bridge as b

thread = "11111111-2222-4333-8444-555555555555"
def put(kind, **payload):
    with log.open('a', encoding='utf8') as f:
        print(json.dumps(dict(timestamp=datetime.now(timezone.utc).isoformat(), type=kind, payload=payload)), file=f)
def ask(turn, count=1):
    put("event_msg", type="task_started", turn_id=turn)
    put("response_item", type="function_call", call_id="ask-"+turn, name="request_user_input_async",
        arguments={"questions":[dict(title="Color "+str(i), options=["Red","Blue"]) for i in range(count)]})
    put("response_item", type="function_call_output", call_id="ask-"+turn, output='{"accepted":true}')
    return [dict(thread=thread,qid=k,choice=1,followup=True) for k in b.current_questions(thread)]

with tempfile.TemporaryDirectory(dir=Path.cwd()) as temp:
    b.CODEX_HOME=Path(temp)
    b.JOBS=Path(temp)/"jobs"
    log=b.CODEX_HOME/"sessions/2026/01/01"/("rollout-"+thread+".jsonl")
    log.parent.mkdir(parents=True)
    put("session_meta", id=thread, cwd=temp)
    req,=ask('one')
    put("event_msg",type="task_complete",turn_id="one",last_agent_message="Waiting")
    assert b.answer_question(req).get("accepted"), "late Telegram answer disappeared"
    assert b.answer_question(req).get("closed")
    assert not b.current_questions(thread), "never relay a completed answer through another active hook"
    assert any(e.get("qid")==req["qid"] for e in b.scan_entry(log,{},0,{})["events"])
    batch=dict(pending=[req])
    with patch.object(b,"resume",return_value=dict(accepted=True)) as launch:
        assert not b.answer_status(batch)["states"]
        data=launch.call_args.args[0]
        assert data["thread"]==thread and "Blue" in data["prompt"] and data["_answerTurn"]=="one"
        assert not b.answer_status(batch)["states"] and launch.call_count==1
        put("event_msg",type="task_started",turn_id="two")
        job=b.JOBS/data["message"]
        job.mkdir(exist_ok=True)
        b.workspace.receipt(job,thread,"started")
        assert b.answer_status(batch)["states"][req["qid"]]=="delivered"
        assert launch.call_count==1
    assert b.answer_question(req)["closed"]
    req,=ask("uncertain")
    with patch.object(b.task_control,"_live_steer_worker",return_value=True), \
         patch.object(b.task_control,"handle_control",return_value={"unknown":True}):
        assert b.answer_question(req)["unknown"]
    put("event_msg",type="task_complete",turn_id="uncertain")
    with patch.object(b,"resume") as launch:
        assert b.answer_status(dict(pending=[req]))["states"][req["qid"]]=="unknown"
        assert not launch.called
    req,=ask("long")
    assert b.answer_question(dict(thread=thread,qid=req["qid"],followup=True,answer="A"*4050))["tooLong"]
    assert b.answer_question(req)["accepted"]
    req,=ask("cancel")
    put("event_msg", type="turn_aborted",turn_id="cancel")
    assert b.answer_question(req)["closed"]
    req,=ask("pc")
    put("event_msg",type="task_complete",turn_id="pc")
    put("response_item",type="message",role="user",content=[dict(text="<send_user_message_question_reply>ask-pc")])
    assert b.answer_question(req)["closed"]
    req,=ask("old")
    put("event_msg",type="task_complete",turn_id="old")
    ask('new')
    assert b.answer_question(req)["closed"]
    first,second=ask("many",2)
    assert b.answer_question(first)["accepted"]
    put("event_msg",type="task_complete",turn_id="many")
    with patch.object(b,"resume",return_value=dict(accepted=True)) as launch:
        assert not b.answer_status(dict(pending=[first]))["states"] and not launch.called
        assert b.answer_question(second)["accepted"]
        b.answer_status(dict(pending=[first,second]))
        assert launch.call_count==1 and launch.call_args.args[0]["prompt"].count("Blue")==2
        data=launch.call_args.args[0]
    ask('changed')
    with patch.object(b.subprocess,'Popen') as launch:
        assert not b.resume(data).get("accepted") and not launch.called
print("PASS async questions after completion, grouping, no replay, expiry on new turn or PC reply, receipts")
