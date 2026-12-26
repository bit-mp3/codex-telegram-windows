# ![Codex ⇄ Telegram für Windows und macOS](docs/wordmark.svg)

[English](README.md) · [Русский](README.ru.md) · [Español](README.es.md) · **Deutsch** · [Français](README.fr.md) · [Português (BR)](README.pt.md) · [Українська](README.uk.md)

| Windows | macOS |
| :---: | :---: |
| [**Download ZIP**](https://github.com/bit-mp3/codex-telegram-windows/releases/download/v0.19.0/codex-telegram-windows-v0.19.0.zip) · [**Anleitung**](#einrichtung) | [**Download ZIP**](https://github.com/bit-mp3/codex-telegram-windows/releases/download/v0.19.0/CodexTelegram-macOS-v0.19.0.zip) · [**Anleitung**](docs/macos.md#install) |
| PowerShell 5.1 · Python 3.10+ | PowerShell 7.4+ · Python 3.10+ |

Bei der ersten Einrichtung gibt jeder Nutzer seinen eigenen BotFather-Token ein.

> Wähle beim ersten Start die Befehle in Telegram. Mit /commands kannst du sie ändern. Systemrechte bleiben unverändert.

[![Windows tests](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/test.yml/badge.svg)](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/test.yml)
[![macOS tests](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/macos.yml/badge.svg)](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/macos.yml)

**Verfolge Codex-Aufgaben vom Handy aus.** Der Bot meldet fertige Aufgaben in Telegram. Antworte direkt auf ein Ergebnis, sende eine Datei oder nutze für jeden Chat ein eigenes Gruppenthema. Für Claude Code und Gemini CLI sind kurze Abschlussmeldungen verfügbar.

[Einrichtung](#einrichtung) · [Befehle](#befehle) · [Gruppenthemen](#gruppenthemen) · [Claude und Gemini](#claude-code-und-gemini-cli) · [Fehlerhilfe](#fehlerhilfe)

### Beispiel einer laufenden Aufgabe

> 🟢 **Mobiler Warenkorb** · GPT-6.3 Astra · High<br>
> `▰▰▰▰▰▰▰▰▱▱` **80%** · 04:32 · ~2 Min.<br>
> Ich prüfe die Kasse auf einem kleinen Bildschirm.<br>
> 📁 7 Dateien geändert · `+342 / −128`
>
> `➕ Ergänzen` `🛑 Stoppen`<br>
> `📊 Statistik` `👁 Vorschau`

**🎛 Steuerzentrale** · Nach der Kopplung kannst du eine Gruppe wählen oder im Privatchat bleiben. Sende `/forum` in einer Gruppe mit Themen und bestätige privat. Sind nur du und der Bot in der privaten Gruppe, sende privat `/control_on`. Öffne `/menu` in jedem Thema. Für Aufgaben verwendet der Bot den verknüpften Chat oder fragt nach dem gewünschten Chat. Meldungen kommen im allgemeinen Thema an. Zurück mit `/control_off` im Privatchat.

> [!IMPORTANT]
> Der Bot liest **alle unterstützten lokalen Chats deines Codex-Profils**. Titel, Auszüge, Rückfragen und freigegebene Dateien können Telegram erreichen. Nutze einen eigenen Bot und zunächst den privaten Chat. Halte den Bot-Token geheim. In einer verknüpften Gruppe sehen alle Mitglieder die neuen Meldungen.

## Pause und Updates

Wähle im neuen Thema nach der ersten Nachricht Modell und Denkaufwand. ★ markiert den Standard. /model ändert spätere Anfragen.

/pause unterbricht einen vom Bot gestarteten Auftrag. /paused zeigt pausierte Aufgaben. /resume setzt die Arbeit mit einer neuen Anfrage im selben Chat fort. Nach einem Absturz meldet der Bot die Unterbrechung, sobald er wieder online ist.

Fortschritt im Privatchat · `/live_on` · `/live_off`.

Schreibe im Thema, antworte auf eine Nachricht oder nutze `/add`. **Jetzt senden** ergänzt die laufende Bot-Aufgabe. **Später senden** stellt den Text in die Warteschlange. Bei fehlender Verbindung kannst du es 15 Minuten lang erneut versuchen. Für Aufgaben aus der Codex-App brauchst du den [Desktop-Hook](docs/results.md#desktop-hook). Er liest die Änderung beim nächsten Werkzeugaufruf. Prüfe die Verbindung mit `/hooks`.

Lange Antworten lassen sich in Telegram aufklappen. Sehr lange Antworten kommen als Textdatei oder verknüpfte Nachrichten im selben Thema.

Ältere Versionen einmal manuell aktualisieren. Ab v0.13.0 unter /updates auf Installieren tippen. Der Bot prüft die SHA-256-Prüfsumme der GitHub-ZIP-Datei, sichert Dateien, prüft den Start und startet neu. Ohne Administratorrechte ausführen.

## Einrichtung

Du brauchst Windows 10 oder 11, Windows PowerShell 5.1, `curl.exe`, [Python ab 3.10](https://www.python.org/downloads/windows/) und [Codex](https://developers.openai.com/codex/). Schließe zuerst eine lokale Aufgabe ab. Um Chats fortzusetzen oder anzulegen, melde dich mit demselben Konto bei [Codex CLI](https://developers.openai.com/codex/cli/) an.

### 1. Bot erstellen

Öffne [@BotFather](https://t.me/BotFather), sende `/newbot` und wähle einen Anzeigenamen und einen eindeutigen Benutzernamen mit der Endung `bot`. Öffne deinen Bot und tippe auf **Start**. Den Token brauchst du erst im verdeckten Eingabefeld auf deinem PC.

### 2. Windows vorbereiten

Öffne PowerShell als normaler Benutzer. Falls du das [ZIP-Archiv](https://github.com/bit-mp3/codex-telegram-windows/archive/refs/heads/main.zip) verwendest, öffne den entpackten Ordner und überspringe die ersten beiden Befehle.

```powershell
git clone https://github.com/bit-mp3/codex-telegram-windows.git
Set-Location codex-telegram-windows
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
```

Für Sprachnachrichten installierst du vor der Einrichtung zusätzlich das folgende Paket.

```powershell
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
```

### 3. Telegram verknüpfen

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language de
```

Gib den Token verdeckt ein. Sende die vollständige angezeigte Zeile `/start <Code>` innerhalb von drei Minuten im privaten Chat an deinen Bot. Prüfe den Bot und die Konto-ID. Bestätige in PowerShell mit `ja`. Mit der Eingabetaste bleiben die folgenden Optionen ausgeschaltet.

| Option | Wirkung |
| --- | --- |
| Chats fortsetzen | Erlaubt Nachrichten an inaktive Chats und neue Aufgaben in Gruppenthemen. Bestehende Chats werden mit Lesezugriff fortgesetzt. |
| Dateien senden | Überträgt geeignete, im Ergebnis verlinkte Dateien automatisch aus `outputs`. |
| Windows-Hinweise | Meldet die Benutzerkontensteuerung und einige Dialoge mit dem App-Namen. Bestätige Zugriffsanfragen am PC. |
| Energieoptionen | Erlaubt Anfragen zum Herunterfahren und Neustarten. Du bestätigst in Telegram und am PC. |
| Spracheingabe | Erfordert die Chatfortsetzung. Whisper small lädt einmalig rund 500 MB für die lokale Transkription herunter. |

Zum Schluss wählst du die [App-Freigaben](#windows-apps). Die Einstellungen und der unter deinem Windows-Konto geschützte Token liegen in `%LOCALAPPDATA%\CodexTelegramWindows`.

### 4. Starten und testen

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Lass das Fenster geöffnet und den PC eingeschaltet. Sende `/status` und starte eine kurze lokale Aufgabe. Der Bot prüft die Protokolle normalerweise alle 3-5 Sekunden. Beim ersten Start überspringt er frühere Ergebnisse. Mit **Strg+C** beendest du ihn.

## Projekte und Themen

Wähle im neuen Thema mit `/projects` oder `/project` einen zuletzt genutzten Ordner. Bestätige nur, wenn die erste Aufgabe dort Dateien ändern darf. Mit Dateizugriff zeigt `/tree` die Ordner, `/read` Text und `/diff` die Unterschiede zu Git HEAD.

Mit `/attach` verknüpfst du ein leeres Thema mit einem freien Chat. `/rename Name` ändert beide Titel. `/topicstatus off` blendet Statussymbole aus und deaktiviert Warnungen bei Verzögerungen. Mit `/topicstatus on` aktivierst du sie wieder.

Ein Symbol im Thementitel zeigt den Status. Die Prozentzahl steht auf der Fortschrittskarte. Für eine normale Frage hast du bis zu einer Stunde Zeit. Eine neue Aufgabe oder ein Abbruch schließt die alte Frage. Einmalige Freigaben laufen nach fünf Minuten ab.

`/fork Name` verzweigt den Chat in ein neues Thema. `/plan on` aktiviert die Planung für folgende unterstützte Aufgaben, `/plan off` deaktiviert sie. `/goal` zeigt das Ziel. Ergänze einen Zieltext oder `pause`, `resume`, `clear`. Bestätige `/compact`, um den Kontext zu kürzen. Die Funktionen hängen von der experimentellen Codex-App-Server-Version ab.

`/agents` erkennt unterstützte Programme, `/usage` zeigt verfügbare Limits und Kontext, `/doctor` prüft Komponenten. Melde dich auf dem Computer bei den Programmen an.

**Standardmäßig deaktiviert.** In der privaten Steuergruppe kopiert `/mirror on` neue Eingaben vom Computer in verknüpfte Themen. Alle mit Lesezugriff können sie sehen. `/mirror off` stoppt das Kopieren. Nur im Privatchat aktiviert `/approvals on` einmalige Freigaben für unterstützte Codex-Anfragen aus Bot-Aufgaben. `/approvals off` schaltet sie ab. Systemdialoge bleiben am Computer.

## Befehle

Die Befehle gehören in den privaten Chat. Für die Verknüpfung einer Gruppe gibt es zusätzlich `/forum` in der Gruppe.

| Befehl | Funktion |
| --- | --- |
| `/menu` | Farbige Schaltflächen für Aufgaben, Apps, PC und Einstellungen öffnen. |
| `/start`, `/help`, `/status` | Einführung, Hilfe oder PC-Status mit Befehlsübersicht anzeigen. |
| `/language`, `/lang de` | Sprache auswählen oder direkt auf Deutsch wechseln. Die Auswahl bleibt gespeichert. |
| `/updates` | Version prüfen. `/updates off` und `/updates on` schalten die Suche nach Updates aus oder ein. |
| `/forum`, `/forum_off` | Gruppenthemen einrichten, Verbindung prüfen oder zur privaten Zustellung zurückkehren. |
| `/active`, `/progress` | Laufende Chats anzeigen. **Aktualisieren** ersetzt die bisherige Übersicht. |
| `/codex` | Letzte Chats mit ID anzeigen. Mit `/codex ID Text` eine Aufgabe senden. |
| `/voice` | Anleitung für Sprachnachrichten anzeigen. |
| `/preview` | Vorschauoptionen prüfen oder als Antwort auf ein Ergebnis dessen Bilder abrufen. |
| `/preview_on`, `/preview_off` | Bilder automatisch oder nur auf Anfrage senden. |
| `/apps`, `/apps Chrome` | Freigegebene Apps durchsuchen. |
| `/open Chrome` | Eine App per Namen starten. |
| `/favorites`, `/running` | Favoriten oder freigegebene Apps mit sichtbaren Fenstern anzeigen. |
| `/screenshot` | Am PC mit **Win+Umschalt+S** einen Bereich auswählen, mit **Strg+V** einfügen, prüfen und senden. |
| `/shutdown 30`, `/reboot 10` | Nach 30 Minuten herunterfahren oder nach 10 Minuten neu starten. Ohne Zeitangabe wird die Aktion sofort zur Bestätigung vorgelegt. |
| `/cancel` | Einen geplanten Neustart oder das Herunterfahren abbrechen. |

## Gruppenthemen

1. Erstelle eine private Supergruppe und aktiviere Themen. Falls nötig, erlaube Gruppeneinladungen über `/setjoingroups` bei BotFather. Der Datenschutzmodus kann aktiv bleiben.
2. Du und der Bot brauchen Administratorrechte. Erlaube dem Bot, Themen zu verwalten und Nachrichten sowie Medien zu senden.
3. Sende `/forum@DeinBotName` unter deinem persönlichen Konto in der Gruppe. Prüfe im privaten Bot-Chat Gruppenname und ID und bestätige innerhalb von fünf Minuten.
4. Bei neuer Aktivität legt der Bot pro Chat ein Thema an. Längere Aufgaben erhalten einen laufend aktualisierten Status. Ergebnisse, Fragen, Kontextwarnungen, Dateien und Vorschauen landen dort ohne private Kopie. Nur das verknüpfte Konto kann Aufgaben steuern. Auch Sprachentwürfe sind für alle Gruppenmitglieder sichtbar.
5. Schreibe direkt in ein verknüpftes Codex-Thema. Für einen **neuen Chat** erstellst du ein Thema und sendest den ersten Auftrag als Text. Wähle innerhalb von 15 Minuten ein Modell. Ein Neustart des Bots verwirft die unbestätigte Eingabe. Standardmäßig erhält die erste Aufgabe Schreibzugriff auf einen eigenen Ordner unter `Documents\Codex\Telegram`. Weitere Nachrichten setzen den Chat mit Lesezugriff fort.

Du kannst jeweils eine Gruppe verbinden. Es gibt keinen automatischen Import alter Chats. `/forum_off` im privaten Chat lässt vorhandene Themen und Nachrichten bestehen. PC-Steuerung, Windows-Hinweise, Kontolimits und globale Einstellungen bleiben standardmäßig privat.

## Ergebnisse und Antworten

**Fortschritt und Limits.** `/active` zeigt die Laufzeit und die letzte Meldung. Prozentwerte beruhen auf gemeldeten Planschritten. Schätzungen zur Restzeit hängen von den verfügbaren Daten ab. Bei weniger als 5 % Restkapazität warnt der Bot getrennt vor Kontext- und Kontolimits, sofern Nutzungsdaten vorliegen. Bei aktivierter Chatfortsetzung kannst du aus der Kontextwarnung einen neuen Chat mit Lesezugriff im selben Ordner starten. Er übernimmt Auszüge aus bis zu drei Anfragen und zwei Ergebnissen und wartet höchstens eine Stunde auf die laufende Aufgabe.

**Text und Sprache.** Warte, bis der Chat frei ist. Antworte auf das Ergebnis mit Text oder einer Sprachnachricht von maximal zwei Minuten und 5 MB. Prüfe die lokale Abschrift und den Zielchat und bestätige innerhalb von fünf Minuten. Audio und Text werden über Telegram übertragen.

**Dateien an Codex.** Antworte bei aktivierter Chatfortsetzung auf ein Ergebnis, eine Vorschau oder eine Datei. Sende bis zu zehn Dokumente, Bilder, Videos oder Audiodateien mit je 20 MB. Ein Album ergibt eine Anfrage. Die Beschriftungen dürfen zusammen 4096 Zeichen enthalten. Ohne Beschriftung kannst du später auf die Empfangsbestätigung antworten. Die Dateien bleiben unter `%LOCALAPPDATA%\CodexTelegramWindows\codex-jobs\inbox` gespeichert. Unbekannte oder ausführbare Formate erhalten die Endung `.bin`. Die Freigabe für ausgehende Dateien ist davon unabhängig.

**Ergebnisse von Codex.** Die Zusammenfassung unterstützt Links, Tabellen, Bildergalerien und Dateien. Falls Telegram das gemeinsame Format ablehnt, versucht der Bot eine getrennte Zustellung. Ergänze für visuelle Aufgaben die `AGENTS.md` des Projekts. Ersetze die Beispielpfade durch deine eigenen.

```text
Beginne die Abschlussantwort mit einer kurzen Zusammenfassung ohne vertrauliche Daten.
Speichere nur geprüfte PNGs des Ergebnisses. Ermittle den ersten Pfad in PowerShell mit
& "C:\Bot\.venv\Scripts\python.exe" "C:\Bot\codex_bridge.py" --preview-path
Hänge für weitere Ansichten eine Zahl von 2 bis 10 an. Überspringe fehlende Pfade.
Erfasse keine fremden Fenster und nicht den gesamten Desktop.
Lege fertige Dateien für Telegram im Projektordner outputs ab.
Verlinke jede Datei mit ihrem absoluten lokalen Pfad in der Abschlussantwort.
Bewahre Entwürfe und vertrauliche Daten außerhalb von outputs auf.
```

Für den automatischen Versand kommen im Auftrag erstellte oder aktualisierte Dateien bis 50 MB infrage.

**Rückfragen.** Wähle eine Schaltfläche oder antworte mit eigenem Text. Damit eine laufende Aufgabe die Antwort erhält, aktiviere die Chatfortsetzung und ergänze `%USERPROFILE%\.codex\AGENTS.md` unter Beibehaltung der vorhandenen Regeln.

```text
Prüfe bei einer gewöhnlichen Rückfrage mit request_user_input_async vor einer Annahme die Antwort in Telegram.
& "C:\Bot\.venv\Scripts\python.exe" "C:\Bot\codex_bridge.py" --wait-answer 15
Wiederhole die Prüfung bei einer erforderlichen Antwort, solange die Frage offen ist, höchstens eine Stunde.
Nur answered enthält eine Antwort. Ordne sie der passenden Frage zu.
Eine direkte Antwort in Codex hat Vorrang und beendet die Prüfung.
Eine Präferenz ist weder ein Befehl noch eine Zugriffsfreigabe.
```

Die Frage kann am PC weiterhin angezeigt werden. Bestätige Berechtigungen ausschließlich am PC.

## Windows-Apps

Wähle `0` zum Deaktivieren, `1` für eine Liste von App-Nummern mit Kommas oder `2` für alle unterstützten Startmenü-Apps einschließlich künftiger Ergänzungen. Der Start erfolgt ohne weitere Nachfrage in deiner Windows-Sitzung. Nutze den Stern für Favoriten. Der Bot akzeptiert keine Pfade, URLs oder Startargumente und zeigt keine Fenstertitel. Passe die Freigabe nur am PC an.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\ConfigureApps.ps1 -Language de
```

## Aufgaben in Telegram

`/tasks` · Nutze ein Codex-Thema oder antworte privat auf ein Ergebnis. Aktiviere die Chatfortsetzung.

- `/model` · Modell und Denkaufwand für weitere CLI-Aufträge.
- `/hooks` · Zustellung an laufende Aufgaben prüfen.
- `/add …` · `/repeat` · `/stop` · Ergänzung einreihen, Anfrage wiederholen, nur Bot-Prozesse stoppen.
- `/queue …` · `/later 30m …` · `/dequeue 1` · Warteschlange, 30 Minuten Verzögerung, per Nummer entfernen. Aufgaben durch eine eigene Zeile trennen `---`.
- `/history` · `/search …` · Verlauf und Suche. Privat in allen lokalen Codex-Chats suchen.
- `/stats` · `/changes` · `/compare` · Zeit, Token, Limits, letzte Änderungen und erste Bilder der letzten zwei Aufgaben mit Vorschau.
- `/files` · `/file ID` · Erlaubte Dateien anzeigen und laden aus `outputs`.
- `/archive` · `/unarchive` · Archivieren und wiederherstellen. Schließt der Eigentümer das Thema, wird der inaktive Chat archiviert.

[CLI · SOCKS5 · shared-projects.json](docs/tasks.md)

## Claude Code und Gemini CLI

**`/claude …` · `/gemini …`** · CLI installieren und am PC anmelden. Sende den Befehl mit Text in einem neuen Thema oder privat. Schreibe im Thema weiter oder antworte auf das Ergebnis. Hooks senden nur Zusammenfassungen.

`/claude status` · `/claude stop` · `/gemini status` · `/gemini stop`

1. Verwende dasselbe Windows-Konto wie für den Bot. Öffne die [JSON-Beispiele](docs/forums.md#claude-code-gemini-cli-and-custom-apps).
2. Ergänze den jeweiligen Eintrag unter `hooks`. Claude Code nutzt `Stop` in `~/.claude/settings.json`, Gemini CLI nutzt `AfterAgent` in `~/.gemini/settings.json`. Ersetze `C:/Bot` durch deinen Ordner. Behalte vorhandene Einstellungen bei.
3. Starte die jeweilige CLI neu und teste eine kurze Aufgabe. Zum Abschalten entfernst du den ergänzten Eintrag.

Andere Anwendungen können ein UTF-8-JSON-Objekt mit `session_id`, `title` und `result` über die Standardeingabe an `python -B "C:/Bot/assistant_events.py" custom` senden. Verwende eine stabile Sitzungs-ID mit App-Präfix. Zusammenfassungen bleiben in `%LOCALAPPDATA%\CodexTelegramWindows\assistant-events`. Der Bot durchsucht nur die letzten sieben Tage. Halte vertrauliche Daten aus den Ergebnissen heraus.

## Fehlerhilfe

- **Keine Nachrichten?** Prüfe `/status`, die Kontoverknüpfung und das offene PowerShell-Fenster. Verwende nur eine Bot-Instanz ohne aktiven Webhook. Der PC muss wach bleiben.
- **Keine Antwort im Thema?** Prüfe `/forum` im privaten Chat, die Administratorrechte, die aktivierte Chatfortsetzung und die Anmeldung bei Codex CLI. Der Bot benötigt lokale Sitzungsprotokolle. Ein belegter Chat muss erst seine Aufgabe beenden.
- **Keine Spracherkennung?** Installiere das optionale Paket. Beende den Bot und wiederhole die Einrichtung mit aktivierter Chatfortsetzung und Spracheingabe.
- **Neue Version?** Der Bot prüft beim Start und alle 15 Minuten die [stabilen Versionen](https://github.com/bit-mp3/codex-telegram-windows/releases/latest) und meldet jede neue Version einmal privat. Zur manuellen Aktualisierung beendest du den Bot, prüfst die Änderungen, führst bei einem Git-Klon `git pull --ff-only` aus und startest ihn erneut.
