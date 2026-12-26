"""Offline workspace selection, file guards, diffs, snapshots and CLI detection."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as b
import project_tools as p


with tempfile.TemporaryDirectory() as temp:
    root = Path(temp).resolve()
    project = root / "repo"
    source = project / "src"
    source.mkdir(parents=True)
    b.CODEX_HOME = root / "profile"
    b.JOBS = root / "bot" / "codex-jobs"
    b.SCAN_CACHE = root / "cache.json"
    logs = b.CODEX_HOME / "sessions/2026/01/01"
    logs.mkdir(parents=True)
    uid = "11111111-2222-4333-8444-555555555555"
    def add(number, folder):
        row = dict(type="session_meta", payload=dict(id=uid, cwd=str(folder)))
        (logs / f"rollout-{number}.jsonl").write_text(json.dumps(row)+"\n", encoding="utf-8")
    add(1, project)
    add(2, project)
    add(3, root / ".private")
    add(4, Path.home())
    add(5, b.JOBS)
    add(6, "//server/share")
    scope = dict(group="-10099", topic=5)
    def call(action, **kw):
        return p.handle(dict(scope, action=action, **kw), b)
    assert p.selected_path(None, None, b.JOBS) is None
    assert p.selected_path(-10099, 5, b.JOBS) is None
    assert call("tree") == {"missing": True}
    assert call("select", id=str(project), launch=True).get("unavailable")
    choices = call("list")
    assert len(choices["items"]) == 1, choices
    token = choices["items"][0]["id"]
    assert str(project) not in json.dumps(choices)
    assert call("select", id=token, launch=False)["ok"]
    assert p.selected_path(-10099, 5, b.JOBS) is None
    assert call("select", id=token, launch=True)["ok"]
    assert p.selected_path(-10099, 5, b.JOBS) == project
    assert p.selected_path(-10099, 6, b.JOBS) is None
    assert p.selected_path(123, 5, b.JOBS) is None
    assert call("tree", id="stale").get("unavailable")
    script = source / "hello.py"
    script.write_text("print('before')\n", encoding="utf-8")
    if shutil.which("git"):
        def git(*args):
            subprocess.run(["git", "-c", "core.hooksPath=" + str(root / "nohooks"),
                            "-c", "commit.gpgsign=false", "-c", "user.email=demo@example.org",
                            "-c", "user.name=Demo", *args], cwd=project, check=True,
                           stderr=subprocess.PIPE, stdout=subprocess.PIPE)
        git("init")
        git("add", "src/hello.py")
        git("commit", "-m", "fixture")
        script.write_text("print('after')\n", encoding="utf-8")
        diff = call("diff", id=token, path="src/hello.py")
        assert "-print('before')" in diff["text"] and "+print('after')" in diff["text"], diff
    (root / "out.py").write_text("outside\n", encoding="utf-8")
    bad = ["../out.py", "src/../../out.py", str(root / "out.py"), "src//hello.py",
           "C:\\private.py", "file.py:secret", ".env", ".git/config", "private_key.pem",
           "settings.toml", "binary.py", "huge.py", "sensitive.md", "plain.json"]
    for name in (".env", "private_key.pem", "settings.toml", "plain.json"):
        (project / name).write_text("hide", encoding="utf-8")
    (project / "binary.py").write_bytes(b"binary\x00")
    (project / "huge.py").write_bytes(b"h" * (p.MAX_SOURCE + 1))
    (project / "sensitive.md").write_text(("test\n" * 301) + 'password="private"', encoding="utf-8")
    try:
        os.link(root / "out.py", project / "hardlink.py")
        bad.append("hardlink.py")
        (project / "link.py").symlink_to(root / "out.py")
        bad.append("link.py")
        (project / "link").symlink_to(root, target_is_directory=True)
        bad.append("link/out.py")
    except OSError:
        pass
    for name in bad:
        assert call("read", path=name, id=token).get("unavailable"), name
    assert call("read", path="src/hello.py").get("unavailable")
    assert call("read", path="src/hello.py", id=token)["text"] == script.read_text(encoding="utf-8")
    assert call("tree")["items"][0]["name"] == "src"
    assert call("tree", id=token, path="src")["items"][0]["name"] == "hello.py"
    for i in range(10):
        (source / f"notes{i}.md").write_text("📁" * 1450, encoding="utf-8")
    assert len(call("tree", id=token, path="src", page=1)["items"]) == 3
    assert call("read", id=token, path="src/notes0.md", page=1)["text"] == "📁" * 50
    now = time.time()
    data = {"account/300":dict(at=now, minutes=300, left=2, reset=now+432),
            "account/60":dict(at=now, minutes=60, left=87, reset=now-20),
            "context/"+uid:dict(at=now, title="Chat", left=32.3)}
    b.SCAN_CACHE.write_text(json.dumps(dict(files={"session":dict(usage=data)})),encoding="utf-8")
    assert len(call("usage")["limits"]) == 1
    assert call("usage", thread=uid)["contexts"][0]["left"] == 32.3
    assert not call("usage", thread="other")["contexts"]
    with patch.object(b, "find_codex", return_value="local"), patch.object(
            p.providers, "command", side_effect=lambda name: name == "claude"):
        assert call("agents")["agents"] == dict(codex=True, claude=True, gemini=False)
        assert call("doctor")["logs"]
    project.rename(root / "moved")
    project.mkdir()
    try:
        p.selected_path(-10099, 5, b.JOBS)
        raise AssertionError("Replaced workspace accepted")
    except ValueError:
        pass
    assert call("tree").get("unavailable")
    assert call("clear")["ok"]
    assert p.selected_path(-10099, 5, b.JOBS) is None
print("PASS project selection, source isolation, paged browsing, Git, limits and diagnostics")
