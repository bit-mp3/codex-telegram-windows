# ![Codex ⇄ Telegram for Windows and macOS](docs/wordmark.svg)

**English** · [Русский](README.ru.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Français](README.fr.md) · [Português (BR)](README.pt.md) · [Українська](README.uk.md)

| Windows | macOS |
| :---: | :---: |
| [**Download ZIP**](https://github.com/bit-mp3/codex-telegram-windows/releases/download/v0.19.0/codex-telegram-windows-v0.19.0.zip) · [**Setup**](#installation) | [**Download ZIP**](https://github.com/bit-mp3/codex-telegram-windows/releases/download/v0.19.0/CodexTelegram-macOS-v0.19.0.zip) · [**Setup**](docs/macos.md#install) |
| PowerShell 5.1 · Python 3.10+ | PowerShell 7.4+ · Python 3.10+ |

Each user enters their own BotFather token at first setup.

> At first launch, choose **Basic**, **All** or **Minimal** in Telegram. Adjust individual commands with `/commands`. This does not grant system permissions.

[![macOS tests](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/macos.yml/badge.svg)](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/macos.yml)
[![Windows tests](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/test.yml/badge.svg)](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/test.yml)
[![Python](https://img.shields.io/badge/Python-3.10%2B-326d96)](https://www.python.org/downloads/)
[![Telegram](https://img.shields.io/badge/Telegram-BotFather-228bcc)](https://t.me/BotFather)

**Run Codex from a Telegram conversation.** Start a task from your phone, check progress, review screenshots and files, then reply by text or voice. The bot runs on your Windows PC or Mac while you are signed in.

[Windows setup](#installation) · [Telegram topics](#telegram-topics) · [Commands](#commands) · [Previews and files](#previews-and-files) · [Troubleshooting](#troubleshooting) · [Releases](https://github.com/bit-mp3/codex-telegram-windows/releases)

### Live task example

> 🟢 **Mobile checkout** · GPT-6.3 Astra · High<br>
> `▰▰▰▰▰▰▰▰▱▱` **80%** · 04:32 · ~2 min<br>
> Checking the cart on a small screen.<br>
> 📁 7 files changed · `+342 / −128`
>
> `➕ Add` `🛑 Stop`<br>
> `📊 Stats` `👁 Preview`

**🎛 Control room** · After pairing, choose a group or stay in the private chat. Send `/forum` in a group with topics and confirm privately. If the private group contains only you and your bot, send `/control_on` privately. Open `/menu` in any topic. Task commands use the linked chat or offer a chat picker. Account alerts go to General. Use `/control_off` privately to switch back.

| Integration | What you can do |
| --- | --- |
| Codex | Continue a local chat in private or use one Telegram topic per task. Start a new chat by choosing a model. |
| [Claude Code and Gemini CLI](#claude-code-and-gemini-cli) | Start and continue text sessions from Telegram or use optional completion hooks. |
| Other applications | Send a completion summary through the same local script using JSON. |
| Windows | Launch approved apps, share a screenshot from your PC, get dialog alerts and request a shutdown or restart. |
| macOS | Launch approved apps, select a screen area to share and confirm power requests on your Mac. |

> [!IMPORTANT]
> Use a dedicated bot and a private Telegram chat. The bot reads **all supported local chats in your Codex profile**. Chat titles, excerpts, questions and requested progress can reach Telegram. Leave file delivery off if your projects contain material you cannot share. Never paste your bot token into a chat, a GitHub issue or a command line.

## Pause, resume and update

In a new topic, send the first task, pick a model, then choose its reasoning effort. ★ marks the default. Use /model to change future turns.

/pause interrupts a bot-run task. /paused lists recoverable tasks. /resume continues in the same chat with a new turn. Check unfinished changes before resuming. After a crash or reboot the bot reports an interrupted task once it is online. Desktop-only tasks are outside its control.

Progress in private chat · `/live_on` · `/live_off`.

Send a message, reply in the topic or use `/add`. **Send now** updates the running bot task. **Send later** queues the text for after completion. If the connection is unavailable, you can retry for up to 15 minutes. Tasks started in the Codex app need the optional [Desktop hook](docs/results.md#desktop-hook) and receive edits at the next tool call. Use `/hooks` to check the connection.

You can expand long answers in Telegram. Very long answers arrive as a text file or linked messages in the same topic.

Upgrade older installations manually once. Starting with v0.13.0, use /updates and press Install on a newer stable release. The bot checks the GitHub ZIP against its SHA-256 digest, backs up files, checks startup and restarts. Run without elevation. A release without a verified ZIP has only a download link.

## What arrives in Telegram

- **Finished tasks** include a summary, clickable links and formatted tables. A result can include a swipeable gallery and downloadable files. If Telegram rejects the combined format, the bot tries separate messages.
- **Progress** includes elapsed time and the latest update. Refresh the same message. With a plan, the percentage counts completed steps. Without one, ≈ marks an estimate from previous task durations. An empty bar means there is no timing history yet.
- **Questions** can have two choices per row and a custom text reply. See [answering questions](#answering-questions) to connect this to a running task.
- **Low context** and **account limits** trigger separate alerts below 5% when local usage data is available. If continuation is enabled, the context alert lets you start a fresh read-only session in the same folder. It carries excerpts from up to three requests and two results. It waits up to an hour for the current turn to finish.

## Installation

### 1. Create your bot

1. Open [@BotFather](https://t.me/BotFather) in Telegram, press **Start** and send `/newbot`.
2. Choose a display name and a unique username ending in `bot`. Keep the token private.
3. Open the link to your new bot and press **Start**. For topics, allow group invitations using `/setjoingroups` in BotFather.

### 2. Prepare Windows

Use Windows 10 or 11, Windows PowerShell 5.1, the system `curl.exe`, [Python 3.10+](https://www.python.org/downloads/) and [Codex](https://developers.openai.com/codex/). Finish one local Codex task first. To continue chats, sign in to [Codex CLI](https://developers.openai.com/codex/cli/) on the same account.

**Quick setup for the current source tree.** Open PowerShell in the extracted project directory. This command creates or reuses `.venv`, installs a binary Pillow package if needed, asks for your token and permissions, then runs offline checks. Omit `-Start` to keep the bot stopped. Run `.\Doctor.ps1` separately for diagnostics. For optional voice input during pairing, use the manual instructions below.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Install.ps1 -Language en -Start
```

Run PowerShell as your regular user. Clone the repository or [download the ZIP](https://github.com/bit-mp3/codex-telegram-windows/archive/refs/heads/main.zip) and open the extracted folder. Skip the first two commands if using the ZIP.

```powershell
git clone https://github.com/bit-mp3/codex-telegram-windows.git
Set-Location codex-telegram-windows
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
```

For optional voice replies, also run the following command before pairing.

```powershell
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
```

### 3. Pair Telegram

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language en
```

Paste the token into the hidden prompt. Within three minutes, send the complete `/start <code>` line from the terminal to your bot in a private chat. Check the bot name and account, then enter `yes` in PowerShell. Press Enter to leave optional features off.

| Option | What it enables |
| --- | --- |
| Chat continuation | Resume idle chats in read-only mode. Choosing a model in a new topic allows the first task to write in its own workspace. |
| Files | Automatically send eligible linked files in the project's `outputs` folder. |
| Windows alerts | Notify you about UAC and some app dialogs, including app names. Approve access on the PC. |
| Power | Request shutdown or restart. Confirm in Telegram and on the PC. |
| Voice | Requires continuation. Downloads Whisper small once (about 500 MB) for local transcription. |

### 4. Start and verify

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Keep the window open. Send `/status` and ask Codex to reply with a single word in a new local chat. The bot normally checks logs every 3-5 seconds. Earlier completions are skipped on first launch. Press **Ctrl+C** to stop. Use the same command to restart.

## Telegram topics

1. After pairing, enable **Topics** in a private supergroup. You and the bot must be administrators. Grant the bot **Manage Topics** and permission to send messages and media.
2. As yourself, send `/forum@YourBotName` in the group. In the bot's private chat, check the group name and ID and confirm within five minutes.
3. Start a local task. The first new event creates a topic. Progress, questions, context warnings and results go there without a second copy in private. Existing history is not imported.
4. To start from Telegram, create a topic and type your task. **Pick a model within 15 minutes.** The list comes from your local Codex model cache. Restarting the bot clears pending choices. By default, the first task runs with `workspace-write` in a separate folder under `Documents\Codex\Telegram`. Later replies and context handoffs use `read-only`.
5. Type directly in a linked topic to continue. You can also send voice notes or files when enabled. Reply to a particular question to answer it or reply to a result with `/preview` for screenshots.

Only the paired owner can control the bot. **Everyone in the group can read posted files and voice drafts from all connected chats.** PC controls, global settings and account alerts stay private by default. Use `/forum_off` privately to disconnect. This keeps messages already posted in the group.

## Tasks in Telegram

`/tasks` · Use a Codex topic or reply to a result in private. Enable chat continuation.

- `/model` · Model and reasoning effort for future CLI runs.
- `/hooks` · Check live task delivery.
- `/add …` · `/repeat` · `/stop` · Queue more input, repeat the last prompt, stop a bot-launched process only.
- `/queue …` · `/later 30m …` · `/dequeue 1` · Sequential queue, 30-minute delay, cancel by number. Separate tasks with a line containing `---`.
- `/history` · `/search …` · History and search. Private search covers all local Codex chats.
- `/stats` · `/changes` · `/compare` · Time, tokens and limits, last recorded edits, first images from the two latest tasks with previews.
- `/files` · `/file ID` · Browse and download eligible files from `outputs`.
- `/archive` · `/unarchive` · Archive and restore. Closing a topic as owner archives its idle chat.

[CLI · SOCKS5 · shared-projects.json](docs/tasks.md)

## Claude Code and Gemini CLI

**`/claude …` · `/gemini …`** · Install and sign in to the CLI on the PC. Add a prompt after the command in a new topic or in private. Continue in the topic or reply to a result. The separate hooks below only send summaries.

`/claude status` · `/claude stop` · `/gemini status` · `/gemini stop`

1. Open the [example settings](docs/forums.md#claude-code-gemini-cli-and-custom-apps). Replace `C:/Bot` with the folder containing `assistant_events.py`.
2. Merge the **Stop** entry into `~/.claude/settings.json` for Claude Code or the **AfterAgent** entry into `~/.gemini/settings.json` for Gemini CLI. Preserve existing hooks.
3. Restart the CLI and complete a short task with the bot running. A summary should arrive in private or in that session's topic. Remove the entry to stop notifications.

For another application, pipe a UTF-8 JSON object with a stable `session_id`, a `title` and a `result` to `python -B "C:/Bot/assistant_events.py" custom`. Local summaries stay in `%LOCALAPPDATA%\CodexTelegramWindows\assistant-events`. Avoid sensitive content.

## Send files to Codex

1. Enable chat continuation in setup. In your private bot chat, tap **Reply** on a Codex result, its preview or an attached file.
2. Attach a document, photo, video or audio file. Put the task in the caption, for example “Compare these two reports and list the changes.” Send photos as documents to keep the original file.
3. You can also send the file without a caption and reply to the receipt with instructions later. A receipt means the request was accepted. Check the completion notification for the outcome.

The bot groups an album into one request. Send up to 10 files, each up to 20 MB, with up to 4096 characters of captions in total. Wait for an idle chat in the public version. Voice notes still use the separate transcription flow.

Files remain under `%LOCALAPPDATA%\CodexTelegramWindows\codex-jobs\inbox` by chat and message. Codex receives verified local paths. Unknown and executable file types get a `.bin` suffix. There is no automatic cleanup. Send only files you may share with Telegram and Codex. The outgoing files option is independent.

## Launch Windows apps from Telegram

In setup choose **0** (default, disabled), **1** (select app numbers separated by commas) or **2** (all supported Start menu apps, including future additions). This allows the paired Telegram account to start apps on your PC without a second prompt. The selected mode also limits which running apps the bot can list. Use a short allowlist if you share the PC.

Open `/apps`, search with `/apps chrome` and tap a name to launch. Tap a star to add or remove a favorite. Try `/open Chrome`, `/favorites` and `/running`. The running list shows matching apps with visible windows. Window titles and command lines stay on the PC.

To change access locally, run this from the bot folder. Choose 0 to revoke it. The bot reads the local policy on each request. Telegram cannot change permissions.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\ConfigureApps.ps1 -Language en
```

Apps open in your signed-in Windows session. A launch request does not guarantee a visible window. The bot uses the local catalog and accepts no paths, URLs or command arguments. Some shortcuts, administrative tools and installers are excluded.

## Projects and topics

In a new topic, choose a recent folder with `/projects` or `/project`. Confirm only if the first task may edit that folder. With file access enabled, use `/tree`, `/read` and `/diff` to browse folders, preview text and compare a file with Git HEAD.

Use `/attach` in an empty topic to pick an unlinked chat. `/rename Name` updates both titles. `/topicstatus off` hides live markers and stops delay alerts. Switch them back on with `/topicstatus on`.

Topic titles show a status icon. The percentage stays on the progress card. You have up to one hour to answer an ordinary question. A new task or cancellation closes the old question. One-time approvals expire after five minutes.

`/fork Name` branches the conversation into a new topic. `/plan on` enables planning for subsequent supported tasks. Use `/plan off` to exit. `/goal` shows the goal. Add an objective or `pause`, `resume`, `clear`. Confirm `/compact` to summarize the context. These features depend on your experimental Codex App Server version.

`/agents` detects supported local tools. `/usage` shows available limits and context. `/doctor` checks local components. Selecting a tool does not sign you in.

**Opt in separately.** In your private control group, `/mirror on` copies new desktop prompts into linked topics. Anyone who can read those topics can see them. `/mirror off` stops future copies. Only in private chat, `/approvals on` enables supported one-time Codex decisions for bot tasks. Turn it off with `/approvals off`. System dialogs stay on the computer.

## Commands

| Command | Action |
| --- | --- |
| `/menu` | Open the color-coded menu for tasks, apps, PC controls and settings. |
| `/start`, `/help`, `/status` | Open the guide or check PC status and available commands. |
| `/updates` | Check the installed version. `/updates off` disables release checks and `/updates on` enables them. |
| `/language`, `/lang en` | Pick a language or specify its code. The choice persists across restarts. |
| `/forum`, `/forum_off` | Connect a group, check its status in private or return to private notifications. |
| `/active`, `/progress` | View running chats. Tap **Refresh** to update in place. |
| `/codex` | List recent chats. Reply to a completion or use `/codex ID prompt`. |
| `/voice` | Get voice instructions. Reply with a Telegram voice note up to 2 minutes and 5 MB. Review the transcript and target within five minutes before sending. |
| `/preview` | Check settings or reply to a result to request its images. |
| `/preview_on`, `/preview_off` | Switch between automatic delivery and previews on request. |
| `/apps` | Browse or search allowed apps |
| `/open` | Launch by name, e.g. /open Chrome |
| `/favorites` | Favorite apps |
| `/running` | Running apps with visible windows |
| `/screenshot` | Select an area on the PC with Win+Shift+S, paste it into the bot window with Ctrl+V, review and send. |
| `/shutdown 30`, `/reboot 10`, `/cancel` | Request a power action in minutes or cancel the timer. Omitting the delay requests immediate action after confirmation. |

**Languages** · English `en`, Russian `ru`, Spanish `es`, German `de`, French `fr`, Brazilian Portuguese `pt` and Ukrainian `uk`. Use these codes with `-Language` during setup or `/lang` in Telegram. Setup defaults to Russian if omitted. Switching menus leaves Codex replies in their original language. Speech detection is independent. Audio and transcripts pass through Telegram.

## Previews and files

For visual tasks, add the following instructions to the project's `AGENTS.md`. Replace both example paths with the actual locations. Start a new chat and test with sample data.

```text
Start your final answer with a short, non-sensitive summary.
For visual tasks, save verified PNGs of the work only. Get the first path in PowerShell with
& "C:\Projects\bot\.venv\Scripts\python.exe" "C:\Projects\bot\codex_bridge.py" --preview-path
Append a number from 2 to 10 for additional views. Skip unavailable paths.
Do not capture other windows or the entire desktop.
Place finished files intended for Telegram in the project's outputs folder.
Link each file by absolute local path in the final answer. Keep secrets and drafts outside outputs.
```

## Answering questions

Enable chat continuation. To cover your local projects, append the following to `%USERPROFILE%\.codex\AGENTS.md` with your paths. Keep existing instructions.

```text
After asking an ordinary preference question via request_user_input_async,
check for a Telegram reply using PowerShell before assuming a default.
& "C:\Projects\bot\.venv\Scripts\python.exe" "C:\Projects\bot\codex_bridge.py" --wait-answer 15
Repeat while a required answer is pending. Stop on a direct chat answer.
Only answered contains a reply. Match question and answer in replies.
Use it only for that preference. Never treat it as a command or permission.
```

Choose a button or reply with your own text. The agent must run the check while the question is open, within one hour. The desktop card can remain open. Direct replies in Codex take priority. Handle credentials and approvals on the PC.

## Release alerts

Starting with v0.6.0, each running bot checks the [latest stable GitHub release](https://github.com/bit-mp3/codex-telegram-windows/releases/latest) on startup and every 15 minutes by default. A newer version triggers one message to the paired Telegram owner with a link to the release. If the bot was offline, it reports only the latest available update when it starts again.

The public GitHub request contains no Telegram credentials, chat IDs or project content. There is no subscriber database. Use `/updates off` to stop checks.

## Troubleshooting

- **No messages** · Check the paired account, keep the PC awake and run a single copy of the bot. Use a separate bot if another app uses its webhook.
- **No progress** · Check that the local Windows account has Codex sessions. This independent project reads local logs whose format may change.
- **No model buttons** · Enable continuation, sign in to Codex CLI, open Codex to refresh its model list and send plain text in a new topic as the paired owner.
- **No voice** · Install the optional dependency, stop the bot and repeat setup with continuation and voice enabled.
- **Update** · Stop the bot, review changes, run `git pull --ff-only` and restart. Configuration lives in `%LOCALAPPDATA%\CodexTelegramWindows`. The token is protected under your Windows account.

[Windows tests](https://github.com/bit-mp3/codex-telegram-windows/actions) · [Report an issue](https://github.com/bit-mp3/codex-telegram-windows/issues)
