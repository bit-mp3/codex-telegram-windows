"""Offline regression tests for native controls, prompt sync and delivery markers."""
import json
from datetime import datetime, timezone
from pathlib import Path
import tempfile
import sys
from unittest.mock import patch, MagicMock

sys.path.insert(0, sys.argv[1])
import codex_bridge as b
import workspace_control as w

tid = "12345678-2222-4333-8444-555555555555"
child = "12345678-2222-4333-8444-555555555556"


def row(kind, t, **fields):
    return json.dumps(dict(type=kind, timestamp=datetime.fromtimestamp(t, timezone.utc).isoformat(),
                           payload=fields)) + "\n"


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    b.CODEX_HOME = root
    b.JOBS = root / "jobs"
    b.SCAN_CACHE = root / "cache.json"
    path = root / "sessions/2026/01/02" / f"rollout-{tid}.jsonl"
    path.parent.mkdir(parents=True)
    data = row("session_meta", 100, id=tid, cwd=work)
    data += row("event_msg", 101, type="task_started", turn_id="one")
    for at, text in enumerate(["earlier", "hello desktop", "hello telegram", "token=private",
                               "<environment_context>internal", "normal"], 102):
        data += row("event_msg", at, type="user_message", message=text)
    path.write_text(data, encoding="utf-8")
    with patch.object(w.time, "time", return_value=108):
        w.remember(b.JOBS, tid, "hello telegram")
        assert "mirrored" not in b.scan(100, forum=True)
        for _ in range(2):
            result = b.scan(100, forum=True, topics=[tid], mirror_since=103)
            assert [x["text"] for x in result["mirrored"]] == ["hello desktop", "normal"]
        assert not b.scan(100, forum=True, topics=[child], mirror_since=103)["mirrored"]
        assert "hello desktop" not in b.SCAN_CACHE.read_text("utf8")
        assert not b.scan(108, forum=True, topics=[tid], mirror_since=103)["mirrored"]

    with patch.object(b, "find_codex", return_value="fixture"), patch.object(w, "server") as server:
        call = server.return_value.__enter__.return_value
        def ask(action, argument=""):
            return w.handle(dict(thread=tid, action=action, argument=argument), b)
        call.return_value = {"thread": {"id": child}}
        assert ask("fork", "Demo")["thread"] == child
        assert [x.args[0] for x in call.call_args_list] == ["thread/fork", "thread/name/set"]
        call.return_value = {"goal": {"status": "active", "objective": "goal"}}
        assert ask("goal", "goal")["status"] == "active"
        assert call.call_args.args[1] == dict(threadId=tid, objective="goal")
        assert ask("plan", "on")["active"]
        assert w.plan(b.JOBS, tid) == "plan"
        assert not ask("plan", "off")["active"]
        assert not ask("plan", "invalid")["ok"]
        assert w.turn_params(MagicMock(return_value={"data": [{"mode": "plan"}]}),
                             {"model": "demo"}, "plan", tid, "safe")["collaborationMode"]["mode"] == "plan"
        assert not w.handle(dict(thread="../", action="fork"), b)["ok"]
    w.receipt(b.JOBS / "90", tid, "started")
    assert w.receipts(b.JOBS, ["90", "../", "bad"])[0]["status"] == "started"
    assert not b.summary(dict(id=tid, cwd="9000000000000000000"), {})["title"].isdigit()
    assert b.progress_estimate(200, [10, 10, 11, 12, 300, 360, 420], None)[1] == 160
print("PASS fork, goal, plan, prompt sync, receipts, long task estimates")
