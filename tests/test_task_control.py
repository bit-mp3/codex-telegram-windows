import json
import subprocess
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as b
import task_control as c


THREAD = "00000000-0000-0000-0000-000000000001"


def command(action, **options):
    return c.handle_control(dict(thread=THREAD, message="123", action=action, **options), b)


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    b.CODEX_HOME = root
    b.JOBS = root / "jobs"
    log = root / "sessions/2026/01/01" / ("rollout-" + THREAD + ".jsonl")
    log.parent.mkdir(parents=True)

    def append(kind, **payload):
        with log.open("a", encoding="utf-8") as file:
            file.write(json.dumps(dict(type=kind, payload=payload)) + "\n")

    append("session_meta", id=THREAD, cwd=tmp)
    append("event_msg", type="task_started", turn_id="first")
    append("event_msg", type="user_message", message="Demo")
    append("event_msg", type="agent_message", message="assistant")
    (root / "models_cache.json").write_text(json.dumps({"models": [
        dict(slug="test", display_name="Test", visibility="list", supported_in_api=True,
             supported_reasoning_levels=[dict(effort="medium")], default_reasoning_level="medium"),
        dict(slug="hidden", visibility="hide", supported_in_api=True)
    ]}), encoding="utf-8")
    assert len(command("models")["models"]) == 1
    assert "error" in command("setmodel", model="hidden")
    assert "error" in command("setmodel", model="test", effort="max")
    assert command("setmodel", model="test")["effort"] == "medium"
    args = ["codex", "exec", "--sandbox", "read-only", "resume", THREAD, "-"]
    new = c.apply_model(args, THREAD, b.JOBS)
    assert new[:6] == ["codex", "exec", "-m", "test", "-c", 'model_reasoning_effort="medium"']
    assert new[6:] == args[2:]
    assert "error" in c.handle_control(dict(action="stop", thread="../bad"), b)
    assert "error" in command("stop")
    assert "error" in command("archive")
    assert "error" in command("repeat")
    with patch.object(b, "find_codex", return_value="codex.exe"), patch.object(c.subprocess, "run") as call:
        call.return_value.returncode = 0
        assert command("add", prompt="more") == dict(chooseDelivery=True, thread=THREAD,
                                                     turn="first", immediate=False)
        call.assert_not_called()
    process = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(20)"])
    try:
        tracker = c.track_process(process, THREAD, b.JOBS)
        assert "error" in command("stop", turn="other")
        assert process.poll() is None
        assert command("stop", turn="first")["ok"]
        assert tracker.done.wait(1) and tracker.stopped
        assert process.poll() is not None
    finally:
        if process.poll() is None:
            process.terminate()
        process.wait(timeout=5)
    assert c.was_stopped(THREAD, "first", b.JOBS)
    assert not c.was_stopped(THREAD, "next", b.JOBS)
    with patch.object(b, "resume", return_value={"accepted": True}) as submit:
        assert command("repeat")["ok"]
        assert submit.call_args.args[0]["prompt"] == "Demo"
    with patch.object(b, "find_codex", return_value="codex.exe"), patch.object(c.subprocess, "run") as call:
        call.return_value.returncode = 0
        assert "error" in command("unarchive")
        assert command("archive")["ok"]
        assert call.call_args.args[0] == ["codex.exe", "archive", THREAD]
        assert command("unarchive")["ok"]
        assert call.call_args.args[0] == ["codex.exe", "unarchive", THREAD]
    append("event_msg", type="user_message", message="<environment_context>test")
    assert "error" in command("repeat")
    run = c.run_tracked(THREAD, b.JOBS, [sys.executable, "-c", "print(input())"],
                        input=b"hello", stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    assert run.returncode == 0 and run.stdout.strip() == b"hello"

print("PASS task control, model limits, queue, exact cancellation, repeat and archive")
