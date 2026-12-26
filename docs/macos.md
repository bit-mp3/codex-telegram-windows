# Codex Telegram for macOS

[English](#install) · [Русский](#установка) · [Releases](https://github.com/bit-mp3/codex-telegram-windows/releases/latest)

## Install

1. Sign into Codex on this Mac and finish one local task. For replies and new tasks, make sure Codex CLI is signed in under the same macOS account. The bot looks for `codex` on PATH and in Codex.app.
2. Install [Python 3.10+](https://www.python.org/downloads/macos/) and [PowerShell 7.4+](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell-on-macos). Verify both in Terminal with `python3 --version` and `pwsh --version`.
3. Open [@BotFather](https://t.me/BotFather) in Telegram, send `/newbot`, choose a name and a username ending in `bot`. Keep the token private. Each installation needs a separate bot if more than one device is running.
4. Extract the **entire** `CodexTelegram-macOS-*.zip` from Releases. In Terminal, change to the extracted folder containing `macos` and run `bash macos/Install.command` as your regular user. The installer uses a private Python virtual environment with Pillow. The installer prompts are in English or Russian. The Telegram interface supports seven languages.
5. Choose a language and paste your own token into the hidden BotFather prompt. Press Enter to detect your Telegram ID or enter the ID to restrict pairing. Send the exact `/start <code>` printed by Terminal **privately to your bot** within three minutes. Check the username and ID before confirming on the Mac.
6. Enable only the options you need. Replies can start Codex tasks on this Mac. File delivery, local voice transcription, power requests, app launching and adding preview instructions to your Codex profile are optional. Send `/start` and `/status` to check the connection.

### First launch in Telegram

After pairing, the bot displays a command picker. Start with **Basic**, **All** or **Minimal**, then tap individual commands. Green checks mark enabled commands. Changes are saved immediately for this bot across chats. Reopen the picker with `/commands` or through **Menu > Settings**. The four navigation commands `/start`, `/help`, `/menu` and `/commands` always work. You can still cancel a pending power action or disconnect an existing group. Selecting commands does not grant system permissions or turn off automatic notifications.

### Answering questions

For ordinary preferences, tap an option or reply to the question in Telegram. A saved answer is pending until Codex receives it. An active bot-managed task can receive it directly. Desktop chats can use the [optional Desktop hook](https://github.com/bit-mp3/codex-telegram-windows/blob/main/docs/results.md#desktop-hook) or a running `--wait-answer` check. This does not press the button in the Codex window. Approvals stay on the computer.

### Using the bot

- Try `/active` and reply to a finished result. For groups, follow the [topic guide](../README.md#telegram-topics). Everyone in the group can read its messages and files.
- The user LaunchAgent starts at login. The Mac must be awake and online. Signing out stops the agent. The Windows system dialog watcher is unavailable on macOS.
- For `/screenshot`, select an area on the active Mac and confirm locally. Check [screen recording permissions](https://support.apple.com/guide/mac-help/control-access-to-screen-and-system-audio-recording-mchld6aa7d23/mac) if necessary. Shutdown and restart require confirmation in Telegram and on the Mac.
- Use `bash macos/Doctor.command` for diagnostics. Reopen the installer to change permissions or rotate the token for the same bot. The update button checks the GitHub asset digest and replaces the runtime. Reinstall from a new archive for changes to dependencies or the login agent.
- Personal data lives in `~/Library/Application Support/CodexTelegram`. The token is stored in plain text in a private `config.json` (0600) inside a 0700 folder. Keep the folder private, including backups. The LaunchAgent plist contains no token.
- Run `bash macos/Uninstall.command` to remove autostart. You can keep your data or move it to Trash. Revoke a compromised or retired token through BotFather.

## Установка

1. Войдите в Codex на Mac и завершите одно локальное задание. Для ответов и новых задач войдите в Codex CLI под тем же пользователем macOS. Бот ищет команду `codex` в PATH и внутри Codex.app.
2. Установите [Python 3.10 или новее](https://www.python.org/downloads/macos/) и [PowerShell 7.4 или новее](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell-on-macos). Проверьте версии в Терминале командами `python3 --version` и `pwsh --version`.
3. В Telegram откройте [@BotFather](https://t.me/BotFather), отправьте `/newbot`, задайте имя и уникальный логин с окончанием `bot`. Сохраните токен в тайне. Если Windows и Mac работают одновременно, создайте для Mac отдельного бота.
4. Скачайте из релиза `CodexTelegram-macOS-*.zip` и распакуйте архив целиком. В Терминале перейдите в распакованную папку, где лежит каталог `macos`. Выполните `bash macos/Install.command` без sudo. Установщик создаст отдельное окружение Python с Pillow.
5. Выберите `ru`. Вставьте свой токен в скрытое поле в Терминале. Нажмите Enter для определения Telegram ID или укажите свой числовой ID вручную. В течение трёх минут отправьте строку `/start <код>` из Терминала **в личку своему боту**. Проверьте имя бота и ID, затем подтвердите привязку на Mac.
6. Выберите разрешения. Ответы позволяют запускать задания Codex на этом Mac. Отправка файлов, локальное распознавание голоса, управление питанием, запуск приложений и добавление правил превью в профиль Codex подключаются отдельно. Отправьте боту `/start` и `/status`.

### Первый запуск в Telegram

После привязки бот предложит выбрать набор **Основные**, **Все** или **Минимум**. Нажмите на отдельную команду, чтобы изменить её состояние. Зелёная галочка означает, что команда включена. Выбор сохраняется сразу для всех чатов этого бота. Чтобы изменить набор, отправьте `/commands` или откройте **Меню > Настройки**. Команды `/start`, `/help`, `/menu` и `/commands` доступны всегда. Отменить запланированное выключение или отключить уже привязанную группу можно даже при минимальном наборе. Выбор команд не меняет системные разрешения и автоматические уведомления.

### Ответы на вопросы

Выберите вариант кнопкой или ответьте текстом в Telegram. Галочка появится после передачи ответа. Для чатов, открытых на компьютере, включите при установке добавление правил Codex. Чат должен проверять ответы командой `--wait-answer`. Вопрос в самом окне Codex может остаться видимым. Подтверждения доступа остаются на компьютере.

### Работа и обслуживание

- Проверьте `/active` и ответьте на готовый результат. Для подключения группы откройте [инструкцию по темам](../README.ru.md#темы-группы). Сообщения и файлы увидят все участники группы.
- Бот запускается при входе в учётную запись macOS. Для доставки нужен включённый Mac с интернетом. Во время сна и после выхода из учётной записи бот недоступен. Отслеживание системных диалогов Windows на Mac не работает.
- Для `/screenshot` выделите область на Mac и подтвердите отправку. При необходимости проверьте [доступ к записи экрана](https://support.apple.com/guide/mac-help/control-access-to-screen-and-system-audio-recording-mchld6aa7d23/mac). Выключение и перезагрузка требуют подтверждения в Telegram и на Mac.
- Для диагностики выполните `bash macos/Doctor.command`. Чтобы поменять разрешения или токен того же бота, повторно запустите установщик. Обновление по кнопке проверяет контрольную сумму архива GitHub и заменяет рабочие файлы. Для обновления зависимостей или автозапуска запустите установщик из новой версии.
- Настройки лежат в `~/Library/Application Support/CodexTelegram`. Токен хранится открытым текстом в личном файле `config.json` с правами 0600, права папки 0700. Не пересылайте эту папку и её резервные копии. В файле автозапуска токена нет.
- Команда `bash macos/Uninstall.command` убирает автозапуск. Можно оставить данные или переместить их в Корзину. Если токен стал известен посторонним или больше не нужен, отзовите его в BotFather.

Для отправки дополнений и ответов в текущую задачу из приложения см. [настройку обработчика](https://github.com/bit-mp3/codex-telegram-windows/blob/main/docs/results.md#desktop-hook).
