"""Exercise the Telegram answer relay without network access or a Codex account."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as b
import task_control as control


def record(kind, **payload):
    with log.open("a", encoding="utf-8") as f:
        f.write(json.dumps(dict(timestamp=datetime.now(timezone.utc).isoformat(), type=kind, payload=payload)) + "\n")


def ask(number):
    record("event_msg", type="task_started", turn_id=str(number))
    record("response_item", type="function_call", call_id=f"q{number}", name="request_user_input_async",
           arguments=dict(questions=[dict(title="Which color?", options=["Синий", "Blue"])]))
    qid, = b.current_questions(thread)
    return dict(thread=thread, qid=qid, choice=0)


thread = "11111111-2222-4333-8444-555555555555"
with tempfile.TemporaryDirectory(dir=Path.cwd()) as temp:
    root = Path(temp)
    b.CODEX_HOME = root
    os.environ["CODEX_THREAD_ID"] = thread
    log = root / "sessions/2026/01/01" / f"rollout-{thread}.jsonl"
    log.parent.mkdir(parents=True)
    b.JOBS = root / "AppData/Local/TestBot/codex-jobs"
    record("session_meta", id=thread, cwd=temp)
    req = ask(1)
    assert b.wait_answer(0)["status"] == "waiting"
    result = b.answer_question(req)
    assert result["accepted"] and not result["delivered"]
    assert b.answer_question(req)["closed"]
    batch = {"pending": [req]}
    assert not b.answer_status(batch)["states"]
    with patch.object(Path, "home", return_value=root), patch.object(sys, "platform", "win32"), \
            patch.object(b, "JOBS", root / "Packages/OpenAI.Codex/AC/#!sandbox.123/TestBot/codex-jobs"):
        assert not b.JOBS.exists()
        answer = b.wait_answer(0)
        assert answer["replies"][0]["answer"] == "Синий"
        record("response_item", type="custom_tool_call_output", output=[
            dict(type="input_text", text="Exit 0"), dict(type="input_text", text=json.dumps(answer))])
        assert b.wait_answer(0)["status"] != "answered"
        assert not b.JOBS.exists()
    assert b.answer_status(batch)["states"][req["qid"]] == "delivered"
    assert b.wait_answer(0)["status"] != "answered"
    req = ask(2)
    assert b.answer_question(req)["accepted"]
    record("event_msg", type="task_complete", turn_id="2")
    assert b.answer_status({"pending": [req]})["states"][req["qid"]] == "closed"
    req = ask(3)
    with subprocess.Popen([sys.executable, "-c", "import time;time.sleep(20)"]) as process:
        tracker = control.track_process(process, thread, b.JOBS, turn="3", steer=True)
        try:
            with ThreadPoolExecutor(max_workers=1) as pool:
                job = pool.submit(b.answer_question, req)
                packet = None
                for _ in range(80):
                    packet = control.take_steer(tracker)
                    if packet:
                        break
                    time.sleep(.025)
                assert packet and packet["turn"] == "3" and "Синий" in packet["prompt"]
                control.ack_steer(tracker, packet, True)
                assert job.result()["delivered"]
                assert b.wait_answer(0)["status"] != "answered"
                assert b.answer_question(req)["closed"]
        finally:
            process.terminate()
            process.wait()
            assert tracker.done.wait(2)

    turn = "44444444-2222-4333-8444-555555555555"
    req = ask(turn)
    event = dict(session_id=thread, turn_id=turn, hook_event_name="PostToolUse", tool_response="private")
    add = dict(action="add", message="67", thread=thread, turn=turn, prompt="Поправь цвет")

    def send(action):
        return control.handle_control(dict(add, action=action), b)

    assert not send("add")["immediate"]
    assert b.hook_status({})["state"] == "missing"
    config = root / "hooks.json"
    config.write_text("invalid", encoding="utf-8")
    assert b.hook_status({})["state"] == "unknown"
    config.write_bytes(subprocess.check_output([sys.executable, "-B", b.__file__, "--desktop-hook-config"]))
    assert b.hook_status({})["state"] == "waiting"
    assert b.hook_status({"thread": thread}) == dict(immediate=False, turn=turn, state="waiting")
    assert not b.desktop_inbox(dict(event, agent_id="child"))
    assert not send("add")["immediate"]
    with patch.object(Path, "home", return_value=root), patch.object(sys, "platform", "win32"), \
            patch.object(b, "JOBS", root / "AC/#!sandbox.456/TestBot/codex-jobs"):
        assert not b.desktop_inbox(event)
        assert b.hook_status({"thread": thread})["state"] == "live"
        assert b.hook_status({"thread": turn})["immediate"] is False
        with patch.object(control, "_state", return_value=(thread, "")):
            assert b.hook_status({"thread": thread})["state"] == "waiting"
        assert b.hook_status({})["state"] == "recent"
        assert not b.JOBS.exists()
    assert send("add")["desktop"] and send("add")["immediate"]
    assert b.hook_status({}) == dict(immediate=False, state="recent")
    assert b.hook_status({"thread": thread})["state"] == "live"
    submitted = send("steer")
    assert submitted["ok"] and submitted["pending"]
    assert "error" in send("after")
    pending = dict(qid=submitted["pending"], thread=thread, addition=True)
    assert not b.answer_status(dict(pending=[pending]))["states"]
    assert b.answer_question(req)["accepted"]
    assert not b.desktop_inbox(dict(event, session_id=turn))
    assert not b.desktop_inbox(dict(event, turn_id=thread))
    assert not b.desktop_inbox(dict(event, agent_type="reviewer"))
    first = b.desktop_inbox(event)["hookSpecificOutput"]
    assert first["hookEventName"] == "PostToolUse" and "Синий" in first["additionalContext"]
    assert "private" not in first["additionalContext"]
    assert b.wait_answer(0)["status"] != "answered"
    second = b.desktop_inbox(event)["hookSpecificOutput"]
    assert add["prompt"] in second["additionalContext"]
    assert not b.desktop_inbox(event)
    assert b.answer_status(dict(pending=[pending]))["states"][pending["qid"]] == "delivered"
    add["message"] = "68"
    pending["qid"] = send("steer")["pending"]
    record("event_msg", type="task_complete", turn_id=turn)
    assert not b.desktop_inbox(event)
    assert b.answer_status(dict(pending=[pending]))["states"][pending["qid"]] == "closed"
print("PASS redirected paths, receipts, live and Desktop delivery, isolation, replay and closure")
