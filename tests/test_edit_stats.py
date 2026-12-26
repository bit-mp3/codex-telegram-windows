from datetime import datetime, timezone
import json
import os
from pathlib import Path
import sys
import tempfile
import time

sys.path.insert(0,sys.argv[1])
import codex_bridge as b

thread = "00000000-0000-0000-0000-000000000022"
now = int(time.time()) - 25


def add(at, kind, **data):
    row = dict(type="event_msg", timestamp=datetime.fromtimestamp(now+at, timezone.utc).isoformat(),
               payload=dict(type=kind, **data))
    with log.open("a", encoding="utf-8") as f:
        f.write(json.dumps(row)+"\n")


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp).resolve()
    project = root/"app"
    project.mkdir()
    log = root/"rollout-test.jsonl"
    log.write_text(json.dumps(dict(type="session_meta", payload=dict(id=thread, cwd=str(project))))+"\n")
    add(0,"task_started",turn_id="one")
    for name, when in [("alpha.py",4),("src/beta.py",4),("stale.py",-1),("unrelated.txt",1),
                       ("node_modules/dist.py",4),(".git/config",4),("work/telegram-preview/one.png",4),
                       ("failed.txt",7),("token.env",10)]:
        path=project/name
        path.parent.mkdir(parents=True,exist_ok=True)
        path.write_text("test")
        os.utime(path, (now+when,now+when))
    cmd=dict(type="CommandExecution",status="completed",exit_code=0,duration=dict(secs=2,nanos=0),
             cwd=project.as_uri())
    add(3.75,"item_completed",item=dict(cmd,duration=dict(secs=0,nanos=100_000_000)))
    add(5,"item_completed",item=cmd)
    add(8,"item_completed",item=dict(cmd,status="failed",exit_code=1))
    state={}
    b.read_completions(log,{},now,activity=state)
    live=b.forum_activity(state,now,now+8)["live"]
    assert live["files"] == 2 and live["estimated_files"],live
    assert "beta.py" not in str(state) and "alpha.py" not in str(state)
    assert not list(b.project_mtimes(str(Path.home())))
    assert not list(b.project_mtimes(str(project/"..")))
    add(9,"item_completed",item=dict(type="FileChange",status="completed",
         changes={"alpha.py":dict(type="update",unified_diff="+one\n-two")}))
    add(10,"task_complete",turn_id="one",last_agent_message="ok")
    add(11,"task_started",turn_id="two")
    add(12,"item_completed",item=dict(type="FileChange",status="completed",
        changes={"other.py":dict(type="add",content="line\nline")}))
    add(13,"task_complete",turn_id="two",last_agent_message="ok")
    for state in (None,{}):
        first,second=b.read_completions(log,{},now,activity=state)
        assert first["edit_stats"]["files"]==2 and first["edit_stats"]["estimated_files"]
        assert second["edit_stats"]==dict(files=1,added=2,removed=0,estimated_files=False)
    add(14,"task_started",turn_id="three")
    add(15,"task_complete",turn_id="three",last_agent_message="hello")
    assert not b.read_completions(log,{},now)[-1].get("edit_stats",{}).get("files")
print("PASS shell changes, workspace boundaries, per-turn results and exact patch counts")
