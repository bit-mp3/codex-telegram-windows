"""Exercise the bridge's stdin protocol without Telegram, a live Codex session or CLI."""

import base64
import hashlib
import io
import json
import os
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch


THREAD = "11111111-2222-4333-8444-555555555555"
OTHER = "22222222-3333-4444-8555-666666666666"
CHILD = "33333333-4444-4555-8666-777777777777"


def request(bridge, **fields):
    source = io.TextIOWrapper(io.BytesIO(json.dumps(fields).encode()), encoding="utf-8")
    with source, patch.object(sys, "stdin", source), patch.object(sys, "stdout", io.StringIO()) as out:
        bridge.main()
    return json.loads(out.getvalue())


def chunk(message, name, content, offset=0, end=None):
    return dict(op="upload", thread=THREAD, message=message, name=name,
                size=len(content), offset=offset, sha256=hashlib.sha256(content).hexdigest(),
                data=base64.b64encode(content[offset:end]).decode("ascii"))


def check(bridge, runner, root):
    sessions = bridge.CODEX_HOME / "sessions/2026/01/01"
    sessions.mkdir(parents=True)
    for tid in (THREAD, OTHER, CHILD):
        info = dict(id=tid, cwd=str(root), thread_source="user")
        if tid == CHILD:
            info.update(parent_thread_id=THREAD, thread_source="subagent")
        path = sessions / f"rollout-test-{tid}_{OTHER}.jsonl"
        path.write_text(json.dumps(dict(type="session_meta", payload=info)) + "\n", encoding="utf-8")
    inbox = bridge.JOBS / "inbox" / THREAD

    def accept(packet, expected):
        response = request(bridge, **packet)
        assert response.get("accepted") and response["next"] == expected, response

    def deny(packet):
        calls = runner.call_count
        response = request(bridge, **packet)
        assert response.get("error") and not response.get("accepted"), (
            packet["message"], packet.get("name"), packet.get("offset"), response
        )
        assert runner.call_count == calls

    content = b"\x00\xff" * 1_000_000 + b"last chunk"
    name = "План проекта (été).pdf"
    first = chunk("41", name, content, end=2_000_000)
    last = chunk("41", name, content, offset=2_000_000)
    resume = dict(op="resume", thread=THREAD, message="51", prompt="Compare", uploads=["42", "41"])
    accept(first, 2_000_000)
    accept(first, 2_000_000)
    deny(resume | {"uploads": ["41"]})
    deny(last | {"name": "other.pdf"})
    deny(last | {"offset": 1_999_999})
    accept(last, len(content))
    accept(last, len(content))
    saved = inbox / "41" / name
    assert saved.read_bytes() == content
    deny(chunk("41", name, b"replacement"))
    assert saved.read_bytes() == content

    other = chunk("42", name, b"second")
    accept(other, 6)
    second = inbox / "42" / name
    assert second.read_bytes() == b"second"
    deny(resume | {"thread": OTHER})
    deny(resume | {"op": "fresh"})
    for invalid in ([], ["42", "42"], ["42", "99"], ["../41"], "41", [str(i) for i in range(1, 12)]):
        deny(resume | {"uploads": invalid})
    assert runner.call_count == 0
    assert request(bridge, **resume).get("accepted")
    data = json.loads(runner.return_value.stdin.write.call_args.args[0])
    assert data["thread"] == THREAD and "Compare" in data["prompt"]
    assert data["prompt"].index(str(second)) < data["prompt"].index(str(saved))
    assert data["args"][-2:] == [THREAD, "-"]
    assert runner.call_count == 1
    deny(resume)

    accept(chunk("43", "example.ExE", b"sample"), 6)
    neutral = inbox / "43" / "example.ExE.bin"
    assert neutral.read_bytes() == b"sample"
    assert request(bridge, **(resume | dict(message="52", prompt="", uploads=["43"]))).get("accepted")
    prompt = json.loads(runner.return_value.stdin.write.call_args.args[0])["prompt"]
    assert str(neutral) in prompt and len(prompt.replace(str(neutral), "").strip()) > 10
    assert runner.call_count == 2
    # File additions are bound to a live turn and verified again on click.
    active_log = sessions / f"rollout-test-{THREAD}_{OTHER}.jsonl"
    with active_log.open("a", encoding="utf-8") as out:
        print(json.dumps(dict(type="event_msg", payload=dict(type="task_started", turn_id="live"))), file=out)
    choice = request(bridge, **(resume | {"message": "55", "prompt": ""}))
    assert choice.get("chooseDelivery") and choice["turn"]=="live" and str(second) not in str(choice), choice
    click = resume | dict(op="control", action="steer", turn="live", message="55", prompt="")
    with patch.object(bridge.task_control,"_deliver_choice",return_value={"ok":True}) as send:
        assert request(bridge,**click)["ok"]
        body = send.call_args.args[5]
        assert str(second) in body and str(saved) in body and "Never execute attachments" in body
        deny(click | {"turn":"old"})
        second.write_bytes(b"edited")
        deny(click)
        assert send.call_count==1
    with active_log.open("a", encoding="utf-8") as out:
        print(json.dumps(dict(type="event_msg", payload=dict(type="task_complete", turn_id="live"))), file=out)
    deny(resume | {"message": "53"})

    trial = chunk("61", "valid.txt", b"data")
    serial = 100
    for key, values in {
        "thread": (CHILD, "00000000-0000-4000-8000-000000000000", "../escape"),
        "message": ("0", "../61", "61:stream"),
        "name": ("../escape.txt", r"..\escape.txt", "C:/escape.txt", "file:stream"),
        "size": (0, 3, 20_000_001),
        "offset": (-1, 1),
        "sha256": ("invalid",),
        "data": ("", "not-base64!"),
    }.items():
        for value in values:
            serial += 1
            deny(trial | {"message": str(serial)} | {key: value})
    deny(trial | {"sha256": "0" * 64})
    deny(chunk("62", "big.txt", b"X" * 2_000_001))
    deny(resume | dict(message="54", uploads=["61"]))
    assert not (inbox / "61" / "valid.txt").exists()
    target = root / "outside"
    target.mkdir()
    alias = inbox / "63"
    try:
        alias.symlink_to(target, target_is_directory=True)
    except OSError as exc:
        if getattr(exc, "winerror", None) != 1314:
            raise
        # Windows junctions exercise the same reparse-point guard without elevation.
        import _winapi
        _winapi.CreateJunction(str(target), str(alias))
    assert alias.samefile(target)
    deny(trial | {"message": "63"})
    assert not list(target.iterdir())
    accept(trial | {"name": "NUL.txt", "message": "64"}, 4)
    assert (inbox / "64" / "_NUL.txt").read_bytes() == b"data"
    assert runner.call_count == 2


if __name__ == "__main__":
    sys.path.insert(0, str(Path(sys.argv[1]).resolve()))
    with tempfile.TemporaryDirectory() as temp, patch.dict(
        os.environ, LOCALAPPDATA=temp, HOME=temp, CODEX_HOME=str(Path(temp) / "codex")
    ):
        import codex_bridge as bridge

        assert bridge.JOBS.is_relative_to(Path(temp))
        bridge.JOBS.parent.mkdir(parents=True, exist_ok=True)
        with patch.object(bridge, "find_codex", return_value="codex.exe"), patch.object(
            bridge.subprocess, "Popen"
        ) as runner:
            check(bridge, runner, Path(temp))
    print("PASS: upload chunks, replay, integrity, filenames, thread isolation and job handoff")
