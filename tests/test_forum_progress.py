import json
import sys
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as b


THREAD = "00000000-0000-0000-0000-000000000001"


def append(path, at, kind, **payload):
    row = dict(timestamp=datetime.fromtimestamp(at, timezone.utc).isoformat(),
               type="event_msg", payload=dict(type=kind, **payload))
    with path.open("a", encoding="utf-8") as stream:
        stream.write(json.dumps(row) + "\n")


with TemporaryDirectory() as tmp, patch.object(b.time, "time", return_value=200) as clock:
    root = Path(tmp)
    b.CODEX_HOME = root
    b.JOBS = root / "jobs"
    b.SCAN_CACHE = root / "cache.json"
    folder = root / "sessions/2026/12/14"
    folder.mkdir(parents=True)
    path = folder / "rollout-main.jsonl"
    child = folder / "rollout-child.jsonl"
    for log, parent in ((path, None), (child, THREAD)):
        meta = dict(id=THREAD, cwd="project", parent_thread_id=parent)
        log.write_text(json.dumps(dict(type="session_meta", payload=meta)) + "\n", encoding="utf-8")
        append(log, 100, "task_started", turn_id="first")
    with path.open("a", encoding="utf-8") as stream:
        stream.write(json.dumps(dict(type="turn_context", payload=dict(turn_id="first", model="gpt-6.3-astra", effort="high"))) + "\n")
    append(path, 110, "item_completed", item=dict(type="FileChange", status="completed",
           changes={"one":dict(type="update", unified_diff="+yes\n-no"),"two":dict(type="add",content="line")}))
    append(child, 199, "turn_aborted")
    append(path, 120, "item_completed", item=dict(type="AgentMessage", phase="commentary",
           content=[dict(type="Text", text="[Link](https://example.com) <test> token=hidden")]))
    append(path, 125, "item_completed", item=dict(type="Reasoning", text="hidden"))
    append(path, 130, "plan_update", plan=[dict(status="completed"), dict(status="pending")])
    assert "activity" not in b.scan(150)
    entry, = b.scan(150, forum=True)["activity"]
    assert entry == dict(id=THREAD, title="project", turn="first", started=100, at=130,
                         detail=entry["detail"], ended="", steps=(1, 2), live=entry["live"])
    live = entry["live"]
    assert (live["model"], live["effort"], live["elapsed"], live["remaining"]) == ("gpt-6.3-astra", "high", 100, 100)
    assert (live["files"], live["added"], live["removed"]) == (2, 2, 1)
    assert "50%" in entry["detail"] and "Link <test>" in entry["detail"]
    assert "hidden" not in entry["detail"] and "https" not in entry["detail"]
    with patch.object(b, "read_completions", side_effect=AssertionError("cache miss")):
        clock.return_value = 300
        assert b.scan(151, forum=True)["activity"][0]["detail"] != entry["detail"]
        clock.return_value = 90000
        assert not b.scan(152, forum=True)["activity"]
    clock.return_value = 300
    append(path, 250, "turn_aborted", turn_id="first")
    assert b.scan(200, forum=True)["activity"][0]["ended"] == "aborted"
    assert b.scan(251, forum=True)["activity"] == []
    append(path, 260, "task_started", turn_id="short")
    append(path, 261, "task_complete", turn_id="short", last_agent_message="ok")
    report = b.scan(251, forum=True)
    entry, = report["activity"]
    assert entry["turn"] == "short" and entry["ended"] == "done" and entry["at"] == 261
    assert report["events"][0]["key"] == THREAD + "/short"
    (root / "assistant-events").mkdir()
    def collect_events(base, since, render):
        assert base == root
        return [dict(at=since, **render("hello"))]

    with patch.dict(sys.modules, {"assistant_events": SimpleNamespace(collect_events=collect_events)}):
        assert b.scan(262)["events"] == [dict(at=262, **b.result_content("hello"))]

print("Forum progress tests passed")
