import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, sys.argv[1])
import assistant_events as hooks
import codex_bridge as bridge

with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, LOCALAPPDATA=tmp, HOME=tmp, CODEX_HOME=tmp)
    start = time.time() - 1
    for source, (kind, field, _) in hooks.SOURCES.items():
        payload = dict(session_id="same", cwd=tmp, hook_event_name=kind,
                       documents=["never"], prompt="private", **{field: "Demo <test> password=hidden"})
        run = subprocess.run([sys.executable, "-B", hooks.__file__, source], env=env,
                             input=json.dumps(payload).encode(), capture_output=True, check=True)
        assert json.loads(run.stdout) == {}
    root = (Path(tmp) if os.name == "nt" else Path(tmp) / "Library/Application Support") / bridge.JOBS.parent.name
    hooks.record(root, "gemini", {"hook_event_name": "BeforeAgent"})
    events = hooks.collect_events(root, start, bridge.result_content)
    assert len(events) == len({e["id"] for e in events}) == 3
    assert all(e["external"] and "Demo" in e["brief"] for e in events)
    assert not any(w in str(events) for w in ("hidden", "private", "never", "documents"))
    assert events == hooks.collect_events(root, start, bridge.result_content)
    assert not hooks.collect_events(root, time.time()+1, bridge.result_content)
print("PASS Claude, Gemini and custom completion hooks")
