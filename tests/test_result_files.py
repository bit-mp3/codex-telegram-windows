import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import codex_bridge as b

with tempfile.TemporaryDirectory() as folder:
    root = Path(folder).resolve()
    out = root / "outputs"
    out.mkdir()
    names = ["one.mp3", "two.mp3", "third (mix).mp3"]
    for name in names + ["private.key"]:
        (out / name).write_bytes(b"test")
    (root / "outside.txt").write_bytes(b"test")
    event = dict(started_at=time.time()-5, last_agent_message=(
        "**[one](outputs/one.mp3)**  \n"
        "_[two](outputs/two.mp3)_\n"
        "**[three](<outputs/third (mix).mp3>)**\n"
        "[duplicate](outputs/one.mp3) [outside](outside.txt) [key](outputs/private.key)"))
    docs = b.output_documents(dict(cwd=str(root)), event, time.time())
    assert [Path(doc["path"]).name for doc in docs] == names
    edits = {b.edit_key("outputs/one.mp3", str(root)): [3, 0]}
    stats = b.edit_stats({"edits": edits}, docs)
    assert stats["files"] == 3 and not stats["estimated_files"]
    event["started_at"] = time.time() + 10
    assert not b.output_documents(dict(cwd=str(root)), event, time.time()+11)
print("PASS formatted output links, duplicates, scope and timestamps")
