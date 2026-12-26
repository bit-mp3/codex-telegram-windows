"""Owner-only project selection, source browsing and offline health reports."""
import difflib
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import time
import uuid

import providers


# Only text sources and documentation. No hidden entries, packages or credentials.
SOURCE_TYPES = set("""
.c .cpp .cc .cxx .h .hpp .m .mm .go .java .kt .kts .swift .rs .cs .dart
.py .pyi .js .jsx .ts .tsx .php .rb .scala .lua .sql .r .sh .ps1 .psm1
.html .htm .css .scss .sass .vue .svelte .astro .md .rst .toml .xml .yaml .yml
""".split())
PRIVATE = re.compile(
    r"(?i)(?:^\.|gh[pours]_[a-z0-9_]{20,}|github_pat_|sk-[\w-]{15,}|credential|secret|password|passwd|passphrase|token|keychain|apikey|private.?key|"
    r"service.?account|(?:^|[-_. ])(?:env|keys?|id_rsa|auth|config|settings|cookies?|secrets?)(?:[-_. ]|$)|"
    r"парол|секрет|токен|[<>:|?*\\/\x00-\x1f\u202a-\u202e\u2066-\u2069]|[. ]$)"
)
MAX_SOURCE = 128 * 1024
PAGE = 8


def _safe(p, directory, hidden=False):
    s = p.lstat()
    attrs = getattr(s, "st_file_attributes", 0)
    if (stat.S_ISLNK(s.st_mode) or attrs & stat.FILE_ATTRIBUTE_REPARSE_POINT
            or (not hidden and (attrs & stat.FILE_ATTRIBUTE_HIDDEN
                                or getattr(s, "st_flags", 0) & getattr(stat, "UF_HIDDEN", 0)))
            or not (stat.S_ISDIR(s.st_mode) if directory else stat.S_ISREG(s.st_mode) and s.st_nlink == 1)
            or p.resolve(strict=True) != p):
        raise ValueError("Invalid project entry")
    return s


def _id(p):
    s = _safe(p, True)
    return hashlib.sha256(f"{p}\n{s.st_dev}:{s.st_ino}".encode()).hexdigest()[:24]


def _root(raw):
    # Codex on Windows can store a local drive with the extended path prefix.
    raw = re.sub(r"^\\\\\?\\(?=[A-Za-z]:\\)", "", raw)
    p = Path(raw)
    if (not p.is_absolute() or raw.startswith(("\\\\", "//")) or p.parent == p
            or p in (Path.home(), *Path.home().parents)
            or any(PRIVATE.search(x) for x in p.parts[1:])
            or p.name.lower() in {"windows", "users", "program files", "programdata", "system32", "etc", "usr", "system", "applications", "library"}):
        raise ValueError("Invalid project root")
    _safe(p, True)
    return p


def _recent(bridge):
    seen = set()
    for path in bridge.session_paths()[:120]:
        try:
            info = bridge.metadata(path)
            if not info or not info.get("cwd"):
                continue
            root = _root(info["cwd"])
            if root in seen or root == bridge.CODEX_HOME or root.is_relative_to(bridge.JOBS.parent):
                continue
            seen.add(root)
            yield _id(root), root
        except (OSError, RuntimeError, ValueError, TypeError, KeyError):
            continue


def _selection_file(group, topic, jobs):
    group, topic = str(group), str(topic or 0)
    if not re.fullmatch(r"-?[1-9]\d{0,19}", group) or not re.fullmatch(r"\d{1,20}", topic):
        raise ValueError("Invalid project scope")
    return jobs / "workspace-selection" / f"{group}_{topic}.json"


def _selection(group, topic, jobs):
    path = _selection_file(group, topic, jobs)
    try:
        if _safe(path, False).st_size > 8192:
            raise ValueError("Invalid selection")
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return None
    if data == {}:
        return None
    if not isinstance(data, dict):
        raise ValueError("Invalid selection")
    root = _root(data["path"])
    if data["id"] != _id(root):
        raise ValueError("Project replaced")
    return data


def selected_path(group, topic, jobs):
    """Only explicitly confirmed new-topic selections may override a chat's cwd."""
    if not group or not topic or int(topic) <= 1 or int(group) >= 0:
        return None
    try:
        selection = _selection(group, topic, jobs)
        if not selection or selection.get("launch") is not True:
            return None
        return _root(selection["path"])
    except (OSError, KeyError, RuntimeError, TypeError, AttributeError) as exc:
        raise ValueError("Check project selection") from exc


def _choose(request, bridge):
    data = {}
    if request["action"] == "select":
        key = request["id"]
        root = next((p for id_, p in _recent(bridge) if id_ == key), None)
        if not root:
            raise ValueError("Project expired")
        data = {"id": key, "path": str(root), "launch": request.get("launch") is True}
    path = _selection_file(request["group"], request["topic"], bridge.JOBS)
    path.parent.mkdir(parents=True, exist_ok=True)
    _safe(path.parent, True)
    tmp = path.with_suffix("." + uuid.uuid4().hex)
    with tmp.open("x", encoding="utf-8") as file:
        json.dump(data, file)
    tmp.replace(path)
    return {"ok": True, "name": root.name if data else "", "launch": data.get("launch", False)}


def _entry(root, relative, directory):
    if not relative:
        if directory:
            return root
        raise ValueError("Missing source")
    parts = relative.split("/")
    if len(parts) > 24 or any(not part or PRIVATE.search(part) or len(part) > 180 for part in parts):
        raise ValueError("Invalid relative name")
    path = root
    for part in parts[:-1]:
        path /= part
        _safe(path, True)
    path /= parts[-1]
    if not directory and path.suffix.lower() not in SOURCE_TYPES:
        raise ValueError("Not a source file")
    if _safe(path, directory).st_size > MAX_SOURCE and not directory:
        raise ValueError("Large source")
    return path


def _listing(root, relative, page):
    folder = _entry(root, relative, True)
    entries = []
    with os.scandir(folder) as listing:
        for i, item in enumerate(listing):
            if i >= 2000:
                break
            if (PRIVATE.search(item.name) or item.name.lower() in
                    {"node_modules", "vendor", "__pycache__", "target", "venv", "build", "dist"}):
                continue
            name = "/".join(filter(None, (relative, item.name)))
            try:
                directory = item.is_dir(follow_symlinks=False)
                _entry(root, name, directory)
                entries.append({"path": name, "name": item.name, "directory": directory})
            except (OSError, ValueError, RuntimeError):
                continue
    entries.sort(key=lambda e: (not e["directory"], e["name"].casefold()))
    return _page(entries, page)


def _page(items, page):
    pages = max(1, (len(items) + PAGE - 1) // PAGE)
    page = max(0, min(pages-1, int(page)))
    return {"items": items[page * PAGE:(page + 1) * PAGE], "page": page, "pages": pages}


def _source(path):
    expected = _safe(path, False)
    with path.open("rb") as stream:
        actual = os.fstat(stream.fileno())
        if not os.path.samestat(expected, actual) or actual.st_nlink != 1 or actual.st_size > MAX_SOURCE:
            raise ValueError("Source changed")
        data = stream.read(MAX_SOURCE + 1)
        if len(data) > MAX_SOURCE or not os.path.samestat(actual, _safe(path, False)):
            raise ValueError("Source changed")
        return data


def _head(root, relative):
    # Read a literal blob only. Never invoke project filters, pagers or diff programs.
    git = shutil.which("git.exe" if os.name == "nt" else "git")
    if not git or not Path(git).is_absolute():
        raise ValueError("Git unavailable")
    _safe(root / ".git", True, hidden=True)
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull, GIT_NO_LAZY_FETCH="1",
               GIT_TERMINAL_PROMPT="0", GIT_ALLOW_PROTOCOL="")
    def run(*args):
        return subprocess.run(
            [git, "--no-pager", "--no-replace-objects", "-c", "core.fsmonitor=false",
             "--git-dir=" + str(root / ".git"), "--literal-pathspecs", *args],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL,
            timeout=3, env=env, check=True, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)
        ).stdout
    row = run("ls-tree", "-z", "HEAD", "--", relative)
    if not row:
        return b""
    mode, kind, oid = row.split(b"\t", 1)[0].split()
    if (mode not in (b"100644", b"100755") or kind != b"blob"
            or not re.fullmatch(rb"[0-9a-f]{40,64}", oid) or int(run("cat-file", "-s", oid.decode())) > MAX_SOURCE):
        raise ValueError("Missing baseline")
    return run("cat-file", "blob", oid.decode())


def _plain(data, bridge):
    if b"\x00" in data or len(data) > MAX_SOURCE:
        raise ValueError("Binary source")
    text = data.decode("utf-8-sig").replace("\r\n", "\n")
    # Refuse the full file on credential indicators, including hunk or page boundaries.
    if (bridge.redact_secrets(text) != text or re.search(
            r"(?i)BEGIN [^-\n]*PRIVATE KEY|(?:password|passwd|secret|access[_-]?key|token|pwd|api[_-]?key)"
            r"""['"\s]*[:=]|://[^\s/:]+:[^\s/@]+@|AKIA[A-Z0-9]{16}|eyJ[\w.-]{32,}""", text)):
        raise ValueError("Sensitive source")
    return re.sub(r"[\x00-\x08\x0b-\x1f\u202a-\u202e\u2066-\u2069]", "", text)


def _browse(request, bridge):
    saved = _selection(request["group"], request["topic"], bridge.JOBS)
    if not saved:
        return {"missing": True}
    if request.get("id") and saved["id"] != request["id"]:
        raise ValueError("Project changed")
    root = _root(saved["path"])
    rel = request.get("path", "")
    page = int(request.get("page", 0))
    if request["action"] == "tree":
        result = _listing(root, rel, page)
    else:
        if not request.get("id"):
            raise ValueError("Select source first")
        current = _plain(_source(_entry(root, rel, False)), bridge)
        if request["action"] == "diff":
            previous = _plain(_head(root, rel), bridge)
            current = "\n".join(difflib.unified_diff(previous.splitlines(), current.splitlines(),
                                                      fromfile="HEAD", tofile=rel, lineterm=""))
        pages = max(1, (len(current) + 1399) // 1400)
        page = max(0, min(pages - 1, page))
        result = {"text": current[1400 * page:1400 * (page + 1)], "page": page, "pages": pages}
    return dict(result, name=root.name, id=saved["id"])


def _usage(request, bridge):
    cache = bridge.SCAN_CACHE
    if not cache.is_file() or cache.stat().st_size > 64 * 1024 * 1024:
        return {"limits": [], "contexts": []}
    latest = {}
    now = time.time()
    for entry in json.loads(cache.read_text(encoding="utf-8")).get("files", {}).values():
        for key, sample in entry.get("usage", {}).items():
            at = sample["at"]
            if not 0 < at <= now + 60 or not 0 <= sample["left"] <= 100:
                continue
            if at > latest.get(key, {}).get("at", 0):
                latest[key] = sample
    limits, contexts = [], []
    for key, row in latest.items():
        values = {"at": int(row["at"]), "left": round(row["left"], 1)}
        if key.startswith("account/"):
            reset = int(row.get("reset", 0))
            if reset > now or (not reset and row["at"] > now - 900):
                limits.append(dict(values, minutes=int(row["minutes"]), reset=reset))
        elif key.startswith("context/") and (not request.get("thread") or key == "context/" + request["thread"]):
            title = bridge.brief_result(str(row.get("title", "")))
            contexts.append(dict(values, title=" ".join(title.split())[:55] or "Codex"))
    return {"limits": sorted(limits, key=lambda r: r["minutes"])[:4],
            "contexts": sorted(contexts, key=lambda r: -r["at"])[:4]}


def handle(request, bridge):
    try:
        action = request["action"]
        if action in ("doctor", "agents"):
            agents = {"codex": bool(bridge.find_codex())}
            agents.update({name: bool(providers.command(name)) for name in providers.NAMES})
            result = {"agents": agents}
            if action == "doctor":
                result.update(python=".".join(map(str, sys.version_info[:3])),
                              git=bool(shutil.which("git")), logs=(bridge.CODEX_HOME / "sessions").is_dir(),
                              scan=int(bridge.SCAN_CACHE.stat().st_mtime) if bridge.SCAN_CACHE.exists() else 0,
                              hook=bridge.hook_status({}).get("state", "unknown"))
            return result
        if action == "usage":
            return _usage(request, bridge)
        if action == "list":
            items = [{"name": "/".join(p.parts[-2:]) if len(p.parts) >= 3 else p.name,
                      "id": key} for key, p in _recent(bridge)]
            return _page(items, request.get("page", 0))
        if action in ("select", "clear"):
            return _choose(request, bridge)
        if action in ("tree", "read", "diff"):
            return _browse(request, bridge)
    except (OSError, ValueError, UnicodeError, RuntimeError, TypeError, KeyError, AttributeError,
            subprocess.SubprocessError, OverflowError):
        pass
    return {"unavailable": True}
