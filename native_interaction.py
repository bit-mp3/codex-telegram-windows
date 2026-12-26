"""Short-lived, owner-routed JSON-RPC prompts from this bot's own app-server workers."""
from contextlib import contextmanager
import json
from pathlib import Path
import re
import secrets
import sqlite3
import time

QUESTION = "item/tool/requestUserInput"
EXEC = "item/commandExecution/requestApproval"
PATCH = "item/fileChange/requestApproval"
TTL = 300
QUESTION_TTL = 3600
OWNER = re.compile(r"[1-9][0-9]{0,18}")
DB = "native-requests.sqlite"
ERROR = {"code": -32601, "message": "Unsupported request"}
SENSITIVE = re.compile(
    r"(?i)password|passphrase|secret|access[_ -]?key|token|authorization|cookie|api[_ -]?key|парол|секрет|токен|"
    r"\.env\b|BEGIN [^\n-]*PRIVATE KEY|github_pat_|(?:sk-|gh[pousr]_)[\w-]{14,}|\d{6,}:[\w-]{20,}|"
    r"[\x00-\x08\x0b-\x1f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]")


@contextmanager
def _db(jobs, create=False):
    if create:
        jobs.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(jobs / DB, timeout=1)
    try:
        if create:
            conn.execute("PRAGMA secure_delete=ON")
            conn.execute("CREATE TABLE IF NOT EXISTS consent(owner TEXT PRIMARY KEY)")
            conn.execute("CREATE TABLE IF NOT EXISTS prompts "
                         "(nonce TEXT PRIMARY KEY, expires REAL, alive REAL, data TEXT, answer TEXT)")
        with conn:
            yield conn
    finally:
        conn.close()


def _owner(conn):
    value = conn.execute("SELECT owner FROM consent").fetchone()
    return value[0] if value else ""


def pending(jobs, events=None):
    """Only live cards. Hide duplicate log alerts solely for the same app-server questions."""
    if not (jobs / DB).is_file():
        return []
    try:
        now = time.time()
        with _db(jobs) as db:
            db.execute("DELETE FROM prompts WHERE expires<=? OR alive<?", (now, now - 20))
            items = [dict(json.loads(data), nonce=nonce, answered=answered)
                     for nonce, data, answered in db.execute("SELECT nonce,data,answer IS NOT NULL FROM prompts")]
        if events:
            active = {(i["thread"], i["turn"]) for i in items if i["kind"] == "question"}
            events[:] = [e for e in events if e.get("question") != "request_user_input"
                         or (e.get("id"), e.get("questionTurn")) not in active]
        return [i for i in items if not i.pop("answered")]
    except (OSError, sqlite3.Error, ValueError, KeyError, TypeError):
        return []


def handle(request, jobs):
    """Called only after Telegram checks the paired sender and original message binding."""
    owner = request.get("owner")
    if not isinstance(owner, str) or not OWNER.fullmatch(owner):
        return {"ok": False}
    action = request.get("action")
    with _db(jobs, create=True) as db:
        db.execute("BEGIN IMMEDIATE")
        if action in ("on", "off", "status"):
            if request.get("private") is not True:
                return {"ok": False}
            if action != "status":
                db.execute("DELETE FROM consent")
                if action == "on":
                    db.execute("INSERT INTO consent VALUES (?)", (owner,))
            return {"ok": True, "enabled": _owner(db) == owner}
        if action != "answer":
            return {"ok": False}
        nonce = request.get("nonce")
        now = time.time()
        row = db.execute("SELECT data FROM prompts WHERE nonce=? AND expires>? AND alive>=? AND answer IS NULL",
                         (nonce, now, now - 20)).fetchone()
        if not row:
            return {"ok": False}
        item = json.loads(row[0])
        if item["thread"] != request.get("thread"):
            return {"ok": False}
        choice = request.get("choice")
        if item["kind"] == "question":
            if choice == "text":
                answer = request.get("text")
                if (not isinstance(answer, str) or not answer.strip() or len(answer) > 2000
                        or SENSITIVE.search(answer) or answer.lstrip().startswith("/")):
                    return {"ok": False}
            elif type(choice) is int and 0 <= choice < len(item["options"]):
                answer = item["options"][choice]
            else:
                return {"ok": False}
        else:
            if (request.get("private") is not True or owner != item["owner"] or owner != _owner(db)
                    or choice not in ("accept", "decline")):
                return {"ok": False}
            answer = choice
        db.execute("UPDATE prompts SET answer=? WHERE nonce=?", (answer, nonce))
    return {"ok": True}


def _safe(text, limit):
    if not isinstance(text, str) or not text.strip() or len(text) > limit or SENSITIVE.search(text):
        raise ValueError("Unsafe or incomplete prompt")
    return text


def _questions(params):
    items = []
    ids = set()
    for q in params["questions"]:
        if q.get("isSecret") or q.get("is_secret") or q["id"] in ids:
            raise ValueError()
        ids.add(_safe(q["id"], 150))
        title = _safe(q["question"], 1000)
        options = q.get("options") or []
        labels = [_safe(opt["label"], 180) for opt in options]
        details = [f"{i}. {opt['label']}  {opt.get('description') or ''}".rstrip()
                   for i, opt in enumerate(options, 1)]
        if len(labels) > 12 or len(labels) != len(set(labels)):
            raise ValueError()
        text = _safe("\n".join([title, *details]), 1700)
        items.append(dict(kind="question", text=text, options=labels, qid=q["id"]))
    if not 1 <= len(items) <= 8:
        raise ValueError()
    return items


def _local(path, root):
    entry = (root / path).resolve()
    entry.relative_to(root)
    return entry


def _approval(method, params, root, changes):
    # No blanket, sandbox, remote, network, credential or permission profile approvals.
    if (params.get("grantRoot") or params.get("networkApprovalContext") or params.get("approvalId")
            or params.get("environmentId") or params.get("additionalPermissions")
            or params.get("kind", "command") != "command"):
        raise ValueError()
    if method == EXEC:
        cwd = _local(params["cwd"], root)
        command = _safe(params["command"], 1450)
        text = f"{cwd}\n\n{command}"
    else:
        if not changes:
            raise ValueError()
        lines = [str(root)]
        for change in changes:
            path = _local(change["path"], root)
            kind = change["kind"]
            if kind.get("move_path") or kind.get("movePath"):
                raise ValueError()
            lines.append(f"{kind['type']} {path.relative_to(root)}\n{change['diff']}")
        text = "\n\n".join(lines)
    return dict(kind="command" if method == EXEC else "patch", text=_safe(text, 1700))


class Session:
    def __init__(self, jobs, options, fresh_turn):
        self.jobs = jobs
        self.root = Path(options["cwd"]).resolve()
        self.requests = {}
        self.changes = {}
        self.next_poll = 0
        self.next_heartbeat = 0
        self.owner = ""
        if (fresh_turn and (jobs / DB).is_file() and options.get("sandbox") in ("read-only", "workspace-write")
                and options.get("approvalPolicy") == "never"):
            try:
                with _db(jobs) as db:
                    self.owner = _owner(db)
            except (OSError, sqlite3.Error):
                pass
            if self.owner:
                options["approvalPolicy"] = {"granular": {
                    "rules": True, "sandbox_approval": False, "mcp_elicitations": False,
                    "request_permissions": False, "skill_approval": False}}
        self.writable = options.get("sandbox") == "workspace-write"

    def observe(self, packet, thread, turn):
        params = packet.get("params") or {}
        if not thread or not isinstance(params, dict) or params.get("threadId") != thread:
            return
        if packet.get("method") == "serverRequest/resolved":
            self.discard(params.get("requestId"))
        if self.owner and self.writable and turn and params.get("turnId") == turn:
            item = params.get("item") or {}
            if item.get("type") == "fileChange":
                if packet.get("method") == "item/started":
                    self.changes[item["id"]] = item.get("changes")
                elif packet.get("method") == "item/completed":
                    self.changes.pop(item.get("id"), None)

    def open(self, packet, thread, turn, send):
        rid, method = packet["id"], packet["method"]
        if method not in (QUESTION, EXEC, PATCH):
            send({"id": rid, "error": ERROR})
            return
        if rid in self.requests:
            return
        deny = {"answers": {}} if method == QUESTION else {"decision": "decline"}
        try:
            p = packet["params"]
            if not thread or not turn or p["threadId"] != thread or p["turnId"] != turn:
                raise ValueError()
            if method == QUESTION:
                cards = _questions(p)
            else:
                if not self.owner or (method == PATCH and not self.writable):
                    raise ValueError()
                card = _approval(method, p, self.root, self.changes.get(p["itemId"]))
                cards = [dict(card, owner=self.owner)]
            now = time.time()
            group = {}
            expires = now + (QUESTION_TTL if method == QUESTION else TTL)
            with _db(self.jobs, create=True) as db:
                if method != QUESTION and self.owner != _owner(db):
                    raise ValueError()
                for card in cards:
                    nonce = secrets.token_hex(16)
                    group[nonce] = card.get("qid")
                    data = dict(card, thread=thread, turn=turn)
                    db.execute("INSERT INTO prompts VALUES(?,?,?,?,NULL)",
                               (nonce, expires, now, json.dumps(data)))
            self.requests[rid] = (group, deny, expires)
        except (OSError, ValueError, TypeError, KeyError, AttributeError, sqlite3.Error):
            send({"id": rid, "result": deny})

    def discard(self, rid):
        req = self.requests.pop(rid, None)
        if req:
            try:
                with _db(self.jobs) as db:
                    db.executemany("DELETE FROM prompts WHERE nonce=?", [(n,) for n in req[0]])
            except (OSError, sqlite3.Error):
                pass

    def close(self):
        for rid in list(self.requests):
            self.discard(rid)

    def poll(self, send):
        now = time.time()
        if not self.requests or now < self.next_poll:
            return
        self.next_poll = now + 0.3
        for rid, (group, deny, expires) in list(self.requests.items()):
            result = deny
            if now < expires:
                try:
                    with _db(self.jobs) as db:
                        answers = {}
                        for n in group:
                            if now >= self.next_heartbeat:
                                db.execute("UPDATE prompts SET alive=? WHERE nonce=?", (now, n))
                            row = db.execute("SELECT answer FROM prompts WHERE nonce=?", (n,)).fetchone()
                            if not row:
                                raise ValueError()
                            answers[n] = row[0]
                        if "decision" in deny and self.owner != _owner(db):
                            raise ValueError()
                        if None in answers.values():
                            continue
                        if "answers" in deny:
                            result = {"answers": {qid: {"answers": [answers[k]]} for k, qid in group.items()}}
                        elif next(iter(answers.values())) == "accept":
                            result = {"decision": "accept"}
                except sqlite3.Error:
                    continue
                except (OSError, ValueError):
                    pass
            self.discard(rid)
            send({"id": rid, "result": result})
        if now >= self.next_heartbeat:
            self.next_heartbeat = now + 4
