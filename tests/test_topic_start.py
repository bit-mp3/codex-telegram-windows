import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as b

with TemporaryDirectory() as temp:
    root = Path(temp)
    models = [{"slug": "one", "supported_reasoning_levels": [{"effort":"low"},{"effort":"high"}], "default_reasoning_level":"high", "visibility": "list", "supported_in_api": True},
              {"slug": "two", "visibility": "hide", "supported_in_api": True}]
    (root / "models_cache.json").write_text(json.dumps({"models": models}))
    with patch.object(b, "CODEX_HOME", root), patch.object(b, "JOBS", root / "jobs"), \
            patch.object(b.Path, "home", return_value=root):
        assert b.topic_models() == [{"id": "one", "name": "one", "efforts":["low","high"], "default":"high"}]
        request = {"model": "two", "message": "9111111111111111111", "prompt": "Привет"}
        assert b.launch_topic(request).get("error")
        assert b.topic_status("../bad").get("error")
        request["model"] = "one"
        assert b.launch_topic(dict(request,effort="bad")).get("error")
        request["effort"]="low"
        test_id = "12345678-1111-2222-3333-123456789012"
        job = b.JOBS / ("topic-" + request["message"])
        with patch.object(b, "find_codex", return_value="codex.exe"), patch.object(b.subprocess, "Popen") as start:
            def boot(*args, **kwargs):
                (job / "status.json").write_text(json.dumps({"thread": test_id}))
                return start.return_value
            start.side_effect = boot
            assert b.launch_topic(request)["thread"] == test_id
            assert b.launch_topic(request)["thread"] == test_id
            assert start.call_count == 1
            payload = json.loads(start.return_value.stdin.write.call_args.args[0])
            assert payload["prompt"] == request["prompt"] and payload["prompt"] not in payload["args"]
            assert payload["model"] == "one" and payload["args"] == ["codex.exe", "app-server"]
        worker = root / "worker"
        worker.mkdir()
        code = """
import sys,json
def emit(packet):
    print(json.dumps(packet),flush=True)
for line in sys.stdin:
    r=json.loads(line)
    if r['method']=='initialized':continue
    if r['id']==2:
        assert r['params']['sandbox']=='workspace-write' and r['params']['approvalPolicy']=='never'
        assert r['params']['model']=='one' and r['params']['config']['model_reasoning_effort']=='low'
    if r['id']==3:
        assert r['params']['input'][0]['text']=='Test'
    emit(dict(id=r['id'],result=dict(thread=dict(id='THREAD'),turn=dict(id='T'))))
    if r['id']==3:
        emit(dict(method='turn/completed',params=dict(threadId='THREAD',turn=dict(id='T',status='completed'))))
        break
""".replace("THREAD",test_id)
        payload.update(args=[sys.executable,"-c",code],prompt="Test")
        with patch.object(sys, "stdin") as stream:
            from io import BytesIO
            stream.buffer = BytesIO(json.dumps(payload).encode())
            b.run_topic_job(worker)
        assert json.loads((worker / "status.json").read_text())["thread"] == test_id
        assert not (worker / "failure.json").exists()
print("PASS topic launch, model list, stable ID, argument boundaries, duplicate protection")
