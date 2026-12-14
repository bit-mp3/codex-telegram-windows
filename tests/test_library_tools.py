import base64
import json
import os
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch

sys.path.insert(0,sys.argv[1])
import codex_bridge as bridge
from library_tools import handle_library

one = '11111111-2222-4333-8444-555555555555'
two = '22222222-2222-4333-8444-555555555555'
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp).resolve(strict=True)  # Windows runners may use an 8.3 TEMP alias.
    project = root / "example"
    output = project / "outputs"
    output.mkdir(parents=True)
    jobs = root / "profile" / "codex-jobs"
    jobs.mkdir(parents=True)
    sessions = root / "sessions" / "2026" / "01" / "01"
    sessions.mkdir(parents=True)

    def session(thread, text):
        rows = [{"type":"session_meta","payload":{"id":thread,"cwd":str(project)}}]
        def add(kind, **kw):
            rows.append({"timestamp":"2026-01-01T10:01:00Z","type":"event_msg","payload":dict(type=kind,**kw)})
        add("task_started")
        add("item_completed", item={"type":"UserMessage","content":[{"type":"text","text":text}]})
        add("item_completed", item={"type":"UserMessage","content":[{"type":"text","text":"# AGENTS.md hidden"}]})
        add("item_completed", item={"type":"Reasoning","raw_content":"hidden"})
        add("item_completed", item={"type":"CommandExecution","aggregated_output":"hidden"})
        add("item_completed", item={"type":"FileChange","status":"completed","changes":{
            str(project / "notes.md"):{"type":"update","unified_diff":"--- a\n+++ b\n@@\n-old\n+new\n+second"},
            str(project / "secret.txt"):{"type":"add","content":"hidden"}}})
        add("token_count",info={"total_token_usage":{"total_tokens":99999},"model_context_window":100,
                                "last_token_usage":{"total_tokens":24}},
            rate_limits={"primary":{"used_percent":10,"window_minutes":300}})
        add("task_complete",last_agent_message="Result token=hidden",duration_ms=83000)
        (sessions / f"rollout-{thread}.jsonl").write_text(
            "".join(json.dumps(row)+"\n" for row in rows),encoding="utf-8")

    session(one, "First visible")
    session(two, "Second visible")
    def run(action, **kw):
        return handle_library(dict(dict(action=action, thread=one), **kw),bridge)

    with patch.object(bridge,"CODEX_HOME",root),patch.object(bridge,"JOBS",jobs):
        msg = run("history")["text"]
        assert "First visible" in msg and "Result" in msg and "hidden" not in msg and "Second" not in msg
        assert "Second" in run("search",thread="",query="VISIBLE")["text"]
        assert "Second" not in run("search",query="VISIBLE")["text"]
        stats = run("stats")["text"]
        assert "99,999" in stats and "76.0%" in stats and "90.0%" in stats
        changes = run("changes")["text"]
        assert "+2 / -1" in changes and "notes.md" in changes and "secret" not in changes
        (project / "main.py").write_text("print(1)")
        (output / "credentials.json").write_text("private")
        (output / ".env").write_text("private")
        (output / "wrong.pem").write_text("private")
        outside = root / "outside.txt"
        outside.write_text("hidden")
        os.link(outside, output / "alias.txt")
        try:
            (output / "linked.txt").symlink_to(outside)
        except OSError:
            pass
        good = output / "report.pdf"
        good.write_bytes(b"demo")
        files = run("files")
        assert len(files["files"]) == 1 and "report.pdf" in files["text"]
        code = files["files"][0]
        assert base64.b64decode(run("file",id=code,offset=1)["data"]) == b"emo"
        assert run("file",id=code,thread=two,offset=0)["unavailable"]
        assert run("file",id="../outside.txt",offset=0)["unavailable"]
        good.write_bytes(b"new content")
        assert run("file",id=code,offset=0)["unavailable"]
        (jobs.parent / "shared-projects.json").write_text(json.dumps([str(project)]))
        assert "main.py" in run("files")["text"]
        for n in range(10):
            (output / f"file{n}.txt").write_text("ok")
        assert run("files",page=1)["pages"] == 2

print("PASS history, search scope, token usage, edits, file scope and chunk integrity")
