# ![Codex + Telegram](docs/wordmark.svg)

[English](README.md) · [Русский](README.ru.md) · [Español](README.es.md) · **Deutsch** · [Français](README.fr.md) · [Português (BR)](README.pt.md) · [Українська](README.uk.md)

[Telegram-Themen · Claude Code · Gemini CLI](docs/forums.md)

Erhalte die Ergebnisse lokaler Codex-Aufgaben in Telegram und prüfe unterwegs den Fortschritt. Der Bot liest alle unterstützten lokalen Chats deines Profils. Verwende ihn nur für Projekte, deren Inhalte du über Telegram teilen darfst.

## Windows · PowerShell

1. Öffne [@BotFather](https://t.me/BotFather), sende `/newbot` und wähle einen eindeutigen Benutzernamen mit der Endung `bot`. Halte den Token geheim. Öffne deinen Bot und tippe auf **Start**.
2. Installiere Python ab Version 3.10 unter Windows 10 oder 11. Melde dich bei Codex an und schließe eine lokale Aufgabe ab. Öffne PowerShell mit deinem normalen Benutzerkonto.
3. Führe die folgenden Befehle aus. Überspringe die Zeile mit `faster-whisper`, wenn du nur Text verwenden möchtest.

```powershell
git clone https://github.com/bit-mp3/codex-telegram-windows.git
Set-Location codex-telegram-windows
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language de
```

Gib den Token im verdeckten Eingabefeld ein. Sende die vollständige Zeile mit `/start` innerhalb von drei Minuten als private Nachricht an deinen Bot. Prüfe das Konto und bestätige mit `ja`. Mit der Eingabetaste bleiben optionale Funktionen ausgeschaltet. Für Sprachnachrichten musst du Chatantworten aktivieren und Whisper small herunterladen (etwa 500 MB).

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Lass das Fenster geöffnet. Teste `/status` und `/active`. Antworte auf eine Benachrichtigung mit Text oder einer Sprachnachricht von maximal 2 Minuten und 5 MB. Prüfe vor dem Senden die lokale Abschrift und den Zielchat. Audio und Text werden über Telegram übertragen. Mit `/lang de` wechselst du zu Deutsch. Strg+C beendet den Bot.

## Dateien an Codex senden

Aktiviere Chatantworten und warte, bis die Aufgabe abgeschlossen ist. Antworte auf ein Ergebnis mit einer Datei oder einem Foto. Schreibe die Aufgabe in die Bildunterschrift oder antworte später auf die Empfangsbestätigung. Ein Album wird als eine Anfrage übermittelt. Bis zu 10 Dateien mit je 20 MB bleiben auf dem PC, bis du sie löschst.

## Zugelassene Apps

Apps aus der Ferne starten und offene Apps auflisten. Gib 0 ein, um beide Funktionen zu deaktivieren (Standard), 1 für ausgewählte Apps oder 2 für alle unterstützten Apps im Startmenü, auch künftig hinzugefügte.

Mit /apps Name suchst du eine App, mit /open Name startest du sie. Tippe auf den Stern, um sie zu den Favoriten hinzuzufügen oder daraus zu entfernen.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\ConfigureApps.ps1 -Language de
```

## Befehle

| Telegram | Befehle |
| --- | --- |
| `/menu` | Menü für Chats, Apps, Computer und Einstellungen öffnen. |
| `/start` | Einführung und alle Befehle |
| `/help` | Befehlsübersicht mit Beispielen |
| `/status` | PC-Status und Befehlsübersicht |
| `/updates` | Version anzeigen. `/updates off` deaktiviert die Suche nach Updates, `/updates on` aktiviert sie. |
| `/language` | Sprache der Benutzeroberfläche |
| `/active` | Aktive Chats, Fortschritt und geschätzte Restzeit |
| `/codex` | Letzte Chats und IDs. Nachricht mit /codex ID Text senden |
| `/voice` | So antwortest du per Sprachnachricht |
| `/preview` | Vorschau einstellen oder als Antwort auf ein Ergebnis Bilder abrufen |
| `/preview_on` | Vorschau automatisch senden |
| `/preview_off` | Vorschau nur auf Anfrage senden |
| `/apps` | Zugelassene Apps anzeigen oder suchen |
| `/open` | Per Name starten, z. B. /open Chrome |
| `/favorites` | Favorisierte Apps |
| `/running` | Laufende Apps mit sichtbaren Fenstern |
| `/screenshot` | Screenshot mit Bestätigung am PC anfordern |
| `/shutdown` | PC sofort oder nach der angegebenen Minutenzahl herunterfahren |
| `/reboot` | PC sofort oder zeitgesteuert neu starten |
| `/cancel` | Timer für Herunterfahren oder Neustart abbrechen |
