"""Verify macOS integration contracts without a real Telegram account or installed apps."""
from pathlib import Path
import json
import os
import sys
import tempfile
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import codex_bridge as bridge
import providers
import library_tools

with tempfile.TemporaryDirectory() as temp:
    root = Path(temp).resolve()
    home = root / "Mac User"
    home.mkdir()
    with patch.object(sys, "platform", "darwin"), patch.object(Path, "home", return_value=home):
        assert bridge.data_root() == home / "Library/Application Support/CodexTelegram"
        assert bridge.topic_root() == home / "Codex/Telegram"
        assert bridge.dialog_windows() == []
        assert len(bridge.upload_name("漢" * 100 + ".txt").encode("utf-8")) <= 255
        assert bridge.upload_name("ignored.command").endswith(".bin")
        assert "username" not in library_tools._clean("Output /Users/username/report.pdf", bridge)

        with patch.object(bridge.shutil, "which", return_value=str(home / "bin/codex")) as lookup:
            assert bridge.find_codex() == str(home / "bin/codex")
            lookup.assert_called_once_with("codex")
        with patch.object(bridge.shutil, "which", return_value=None), \
                patch.object(Path, "is_file", return_value=True), patch.object(os, "access", return_value=True):
            assert Path(bridge.find_codex()) == Path("/Applications/Codex.app/Contents/Resources/codex")
        with patch.object(bridge.shutil, "which", return_value=str(home / "bin/claude")) as lookup:
            assert providers.command("claude") == [str(home / "bin/claude")]
            assert providers.command("../shell") is None
            lookup.assert_called_once_with("claude")

        data = bridge.data_root()
        data.mkdir(parents=True)
        allowed = "a" * 24
        with patch.object(bridge, "JOBS", data / "codex-jobs"), patch.object(bridge.subprocess, "run") as run:
            (data / "apps.json").write_text(json.dumps(dict(mode="selected", allowed=[allowed])))
            assert bridge.app_command(dict(action="open", id="b" * 24))["error"] == "appsDenied"
            run.assert_not_called()
            run.return_value.returncode = 0
            run.return_value.stdout = b'{"opened":"Sample"}'
            assert bridge.app_command(dict(action="open", id=allowed, path="bad"))["opened"] == "Sample"
            argv = run.call_args.args[0]
            assert argv[0] == "pwsh" and Path(argv[-1]).name == "MacApps.ps1"
            assert json.loads(run.call_args.kwargs["input"]) == dict(action="open", id=allowed,
                                                                    mode="selected", allowed=[allowed])

    pending = root / "pending"
    pending.write_bytes(b"data")
    target = root / "already there"
    target.write_bytes(b"original")
    try:
        bridge.publish_upload(pending, target)
        raise AssertionError("an upload replaced an existing file")
    except FileExistsError:
        pass
    assert target.read_bytes() == b"original"
    saved = root / "saved.txt"
    bridge.publish_upload(pending, saved)
    assert saved.read_bytes() == b"data" and saved.stat().st_nlink == 1
    with saved.open("r+b") as owner, saved.open("r+b") as second:
        bridge.lock_stream(owner)
        try:
            bridge.lock_stream(second)
            raise AssertionError("duplicate upload writer")
        except OSError:
            pass

print("PASS Mac paths, command discovery, policy, dialog isolation, filenames and exclusive uploads")
