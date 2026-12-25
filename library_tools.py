"""Read-only, owner-requested Codex summaries and scoped project documents."""
import base64
from collections import Counter
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import stat

_TERMS = {
    "ru": "История|Поиск|Статистика|Последние правки Codex|Файлы|Запрос|Ответ|Задач|Время|Токены|Вход|Выход|Контекст|Лимит|Нет данных|Остаток|Файлов|Показаны фрагменты|Новая выборка|минута",
    "en": "History|Search|Statistics|Last Codex edits|Files|Prompt|Answer|Tasks|Time|Tokens|Input|Output|Context|Limit|No data|Remaining|Files|Excerpts|New selection|minute",
    "es": "Historial|Buscar|Estadísticas|Últimos cambios de Codex|Archivos|Pregunta|Respuesta|Tareas|Tiempo|Tokens|Entrada|Salida|Contexto|Límite|Sin datos|Restante|Archivos|Extractos|Nueva selección|minuto",
    "de": "Verlauf|Suche|Statistik|Letzte Codex-Änderungen|Dateien|Anfrage|Antwort|Aufgaben|Dauer|Token|Eingabe|Ausgabe|Kontext|Limit|Keine Daten|Verbleibend|Dateien|Auszüge|Neue Auswahl|Minute",
    "fr": "Historique|Recherche|Statistiques|Dernières modifications Codex|Fichiers|Demande|Réponse|Tâches|Durée|Jetons|Entrée|Sortie|Contexte|Limite|Aucune donnée|Restant|Fichiers|Extraits|Nouvelle sélection|minute",
    "pt": "Histórico|Pesquisa|Estatísticas|Últimas alterações do Codex|Arquivos|Pedido|Resposta|Tarefas|Tempo|Tokens|Entrada|Saída|Contexto|Limite|Sem dados|Restante|Arquivos|Trechos|Nova seleção|minuto",
    "uk": "Історія|Пошук|Статистика|Останні зміни Codex|Файли|Запит|Відповідь|Завдань|Час|Токени|Вхід|Вихід|Контекст|Ліміт|Немає даних|Залишок|Файлів|Уривки|Новий вибір|хвилина",
}
_PRIVATE = re.compile(
    r"(?i)(?:api[_-]?key|credential|private[_-]?key|password|passwd|secret|token|cookie|"
    r"парол|токен|секрет|id_rsa|id_ed25519|\.env(?:\.|$)|^auth\.|^config\.|^state\.json|^settings\.json|"
    r"^node_modules$|^venv$|^__pycache__$|^codex-jobs$|^\.|[:\x00-\x1f\u202a-\u202e\u2066-\u2069])")
_ALLOWED = set(("txt md csv tsv pdf doc docx odt ppt pptx xls xlsx ods odp png jpg jpeg webp gif bmp "
                "mp4 mov mp3 wav ogg webm dwg dxf svg css html py js jsx ts tsx cs cpp h rs go java "
                "xml json yaml yml sql sh ps1 rb php kt swift vue scss toml").split())
_REDACT = re.compile(
    r"(?i)(?:\b(?:github_pat_|gh[pousr]_|sk-|AIza|AKIA)[a-z0-9_\-]{12,}|"
    r"(?:https?|ftp)://[^\s]+|[a-z]:[\\/][^\s]+|/(?:Users|Volumes|private|home)/[^\s]+|-----BEGIN [^-]+KEY-----.*|"
    r"\b[a-z0-9_-]{35,}\b)", re.S)
_INTERNAL = re.compile(
    r"(?is)^\s*(?:<|#\s*AGENTS\.md|Project handoff|Telegram attachments|Briefly acknowledge receipt|"
    r"Continue the following|Never execute attachments)|<environment_context>|<system-reminder>")


def _clean(text, bridge):
    cleaned = bridge.clean_result(text[:32000])
    cleaned = re.sub(rf"(?i)\b({bridge.SECRET_NAME})\b[\"']?\s*(?:[:=]\s*|\s+)[^\n]+",
                     r"\1 [...]", cleaned)
    return " ".join(_REDACT.sub("[...]", cleaned).split())


def _events(path, include_usage=False):
    # Skip huge base64, tool output and private reasoning records before JSON decoding.
    with path.open("rb") as stream:
        for line in stream:
            if b'"event_msg"' not in line[:140] or not line.endswith(b"\n"):
                continue
            if not include_usage and b'"token_count"' in line[:180]:
                continue
            if b'"item_completed"' in line[:200] and not any(
                    x in line[:640] for x in (b'"UserMessage"', b'"FileChange"')):
                continue
            try:
                row = json.loads(line)
            except ValueError:
                continue
            if row.get("type") == "event_msg":
                yield row.get("timestamp"), row.get("payload") or {}


def _messages(path, bridge):
    for date, event in _events(path):
        kind = event.get("type")
        item = event.get("item") or {}
        if kind == "task_complete":
            text = event.get("last_agent_message")
        elif kind == "item_completed" and item.get("type") == "UserMessage":
            text = "\n".join(part.get("text", "") for part in item.get("content", [])
                             if part.get("type") in ("text", "Text"))
        elif kind == "user_message":
            text = event.get("message")
        else:
            continue
        if not isinstance(text, str) or _INTERNAL.search(text):
            continue
        text = text.split("Telegram attachments in order", 1)[0].strip()
        safe = _clean(text, bridge)
        if safe:
            yield bridge.timestamp(date), kind == "task_complete", safe


def _safe_info(path, directory):
    s = path.lstat()
    if getattr(s, "st_file_attributes", 0) & (getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0)
                                             | getattr(stat, "FILE_ATTRIBUTE_HIDDEN", 0)):
        return None
    if getattr(s, "st_flags", 0) & getattr(stat, "UF_HIDDEN", 0):
        return None
    if not (stat.S_ISDIR(s.st_mode) if directory else (stat.S_ISREG(s.st_mode) and s.st_nlink == 1)):
        return None
    return s if path.resolve(strict=True) == path else None


def _documents(info, bridge):
    project = Path(info["cwd"])
    if (not project.is_absolute() or str(project).startswith(("\\\\", "//"))
            or project.parent == project or not _safe_info(project, True)):
        return
    root = project / "outputs"
    allow = bridge.JOBS.parent / "shared-projects.json"
    if allow.is_file() and _safe_info(allow, False):
        paths = json.loads(allow.read_text(encoding="utf-8-sig"))
        if isinstance(paths, list) and any(isinstance(p, str) and Path(p) == project for p in paths):
            root = project
    if not root.is_dir() or not _safe_info(root, True):
        return
    todo, visited = [root], 0
    while todo and visited < 5000:
        folder = todo.pop()
        if not _safe_info(folder, True):
            continue
        for path in sorted(folder.iterdir(), key=lambda p: p.name.casefold()):
            visited += 1
            if visited > 5000:
                return
            if _PRIVATE.search(path.name) or path.name.endswith((" ", ".")):
                continue
            try:
                if _safe_info(path, True):
                    if len(path.relative_to(root).parts) < 8:
                        todo.append(path)
                    continue
                if path.suffix[1:].lower() not in _ALLOWED:
                    continue
                s = _safe_info(path, False)
                if not s or not 0 < s.st_size <= 50_000_000:
                    continue
                data = [info["id"], str(path), s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns]
                code = hashlib.sha256(json.dumps(data).encode()).hexdigest()[:16]
                yield code, path, path.relative_to(project).as_posix(), s
            except OSError:
                continue


def _chunk(request, info, bridge):
    for code, path, _, expected in _documents(info, bridge):
        if request["id"] != code:
            continue
        offset = int(request["offset"])
        if not 0 <= offset < expected.st_size:
            break
        with path.open("rb") as stream:
            actual = os.fstat(stream.fileno())
            if (not os.path.samestat(expected, actual) or actual.st_mtime_ns != expected.st_mtime_ns
                    or actual.st_size != expected.st_size or actual.st_nlink != 1 or not _safe_info(path, False)):
                break
            stream.seek(offset)
            data = stream.read(min(expected.st_size-offset, 768 * 1024))
            if not data or os.fstat(stream.fileno()).st_mtime_ns != actual.st_mtime_ns:
                break
            return {"name": path.name, "size": actual.st_size, "data": base64.b64encode(data).decode()}
    return {"unavailable": True}


def _summary(path, info, bridge, words, changes):
    edits, usage, tokens = {}, {}, {}
    total_ms = tasks = 0
    for date, event in _events(path, not changes):
        kind = event.get("type")
        if kind == "task_started" and changes:
            edits.clear()
        if kind == "task_complete":
            tasks += 1
            total_ms += int(event.get("duration_ms") or 0)
        if kind == "token_count" and not changes:
            bridge.track_usage(usage, event, {"id": info["id"], "title": ""}, bridge.timestamp(date))
            tokens = (event.get("info") or {}).get("total_token_usage") or tokens
        item = event.get("item") or {}
        if kind == "patch_apply_end" and event.get("success"):
            item = event
        elif (kind != "item_completed" or item.get("type") != "FileChange"
              or item.get("status") != "completed"):
            continue
        if not changes:
            continue
        for filename, change in (item.get("changes") or {}).items():
            file = Path(filename)
            if file.is_absolute():
                try:
                    file = file.relative_to(info["cwd"])
                except ValueError:
                    continue
            if any(_PRIVATE.search(x) for x in file.parts):
                continue
            name = file.as_posix()
            counts = edits.setdefault(name, Counter())
            if change.get("type") in ("add", "delete"):
                counts["+" if change["type"] == "add" else "-"] += len(change.get("content", "").splitlines())
            else:
                for line in (change.get("unified_diff") or "").splitlines():
                    if line.startswith(("+", "-")) and not line.startswith(("+++ ", "--- ")):
                        counts[line[0]] += 1
    if changes:
        added = sum(c["+"] for c in edits.values())
        removed = sum(c["-"] for c in edits.values())
        return [f"{words[16]} · {len(edits)}  +{added} / -{removed}"] + [
            f"{name[:160]}  +{c['+']} / -{c['-']}" for name, c in sorted(edits.items())]
    lines = [f"{words[7]} · {tasks}", f"{words[8]} · {bridge.duration(total_ms / 1000)}" if total_ms else ""]
    if tokens:
        for index, key in [(9, "total_tokens"), (10, "input_tokens"), (11, "output_tokens")]:
            if isinstance(tokens.get(key), int):
                lines.append(f"{words[index]} · {tokens[key]:,}")
    for key, sample in usage.items():
        name = words[12] if key.startswith("context/") else f"{words[13]} · {key.split('/')[-1]} min"
        observed = datetime.fromtimestamp(sample["at"]).strftime("%d.%m %H:%M")
        lines.append(f"{name} · {words[15]} {sample['left']:.1f}% ({observed})")
    return [line for line in lines if line]


def handle_library(request, bridge):
    action = request["action"]
    words = _TERMS.get(bridge.LANGUAGE, _TERMS["en"]).split("|")
    thread = request.get("thread") or ""
    if action not in ("history", "stats", "search", "changes", "files", "file"):
        return {"error": bridge.label("unavailable")}
    query = str(request.get("query") or "").strip().casefold()[:120]
    if action == "search" and not query:
        return {"error": "/search …"}
    if thread or action != "search":
        selected = bridge.session_path(thread)
        if not selected or not (info := bridge.metadata(selected)) or info["id"] != thread:
            return {"error": bridge.label("noChat")}
        paths = [selected]
    else:
        paths = bridge.session_paths()
    if action == "file":
        return _chunk(request, info, bridge)
    file_ids = []
    names = bridge.titles()
    if action in ("history", "search"):
        matches = []
        for path in paths:
            try:
                info = bridge.metadata(path)
                if not info:
                    continue
                title = _clean(bridge.summary(info, names)["title"], bridge)[:68]
                for at, answer, text in _messages(path, bridge):
                    pos = text.casefold().find(query) if action == "search" else 0
                    if pos < 0:
                        continue
                    length = 400 if action == "history" else 200
                    start = max(0, pos-65)
                    snippet = ("…" if start else "") + text[start:start+length]
                    if start+length < len(text):
                        snippet += "…"
                    heading = datetime.fromtimestamp(at).strftime("%d.%m.%Y %H:%M")
                    if not thread:
                        heading += " · " + title
                    matches.append((at, f"{heading} · {words[6 if answer else 5]}\n{snippet}"))
            except OSError:
                continue
        rows = [text for _, text in sorted(matches, reverse=True)]
    elif action == "files":
        files = list(_documents(info, bridge))
        rows = [f"{n}. {path[:145]} ({max(1, (s.st_size + 1023)//1024)} KB)\n/file {code}"
                for n, (code, _, path, s) in enumerate(files, 1)]
        file_ids = [code for code, *_ in files]
    else:
        rows = _summary(selected, info, bridge, words, action == "changes")
    heading = words[("history", "search", "stats", "changes", "files").index(action)]
    if thread:
        heading += " · " + _clean(bridge.summary(info, names)["title"], bridge)[:90]
    size = {"history": 4, "search": 5, "files": 8, "stats": 12, "changes": 10}[action]
    pages = max(1, (len(rows)+size-1)//size)
    page = max(0, min(pages-1, int(request.get("page", 0))))
    start = page * size
    heading += f"  {page+1}/{pages}"
    return {"text": heading + "\n\n" + "\n\n".join(rows[start:start+size] or [words[14]]),
            "page": page, "pages": pages, "files": file_ids[start:start+size], "first": start+1}
