# Telegram task controls · Управление задачами

[English](../README.md) · [Русский](../README.ru.md) · [Español](../README.es.md) · [Deutsch](../README.de.md) · [Français](../README.fr.md) · [Português (BR)](../README.pt.md) · [Українська](../README.uk.md)

## English

Use `/tasks` in private or in any topic. In a linked topic, commands such as `/history` and `/model` use that topic’s chat. Otherwise reply to the result or choose a chat using the buttons. The picker expires after five minutes and does not link a new topic. Group selection requires an owner-only control room. A private command can also take a chat UUID after its name. Keep group membership restricted. Members see results, voice drafts, search excerpts and requested files. PC controls stay private by default. Commands require the paired account. Enable continuation before running tasks.

### Live card

The card shows the model and reasoning effort when logged. The bar counts completed steps. Without steps, ≈ marks a time-based estimate using this chat’s history or local task durations. The ETA uses step timing or recent task history. File totals count recorded edits during this turn. Shell commands and external editors may be missing. See [Control room](forums.md#control-room) for group controls.

### Replies and recovery

- Ordinary questions accept answers for up to one hour. If the turn ends first, an answer to its still-open async question can continue the same chat. A new turn, cancellation or a reply on the computer closes the old question. One-time permissions still expire after five minutes.
- Bot-managed turns, including new chats created with a context summary, can receive immediate corrections without a hook. Text, photos and files support immediate or deferred delivery. Desktop turns may still need PostToolUse. Check the history before resending an unconfirmed correction.
- After an OS restart the bot can offer to resume an interrupted task observed before the reboot. Check the project before resuming. Queued work stays paused while the interruption is unresolved.

### Run and monitor

- A topic keeps one progress message per turn. It updates on scans as public Codex messages appear, normally after a 3 second pause during active work or 5 seconds when idle. The API does not stream individual tokens. In private use `/live_on` or `/live_off`. A connected group takes precedence.
- `/add Fix the title too` uses the Codex queue during a running turn. An idle chat receives a new prompt. `/stop` targets only a still-running CLI process started by this bot. It cannot stop a Desktop-owned turn or undo edits. `/repeat` repeats the most recent plain request after confirmation.
- `/model` selects the model and reasoning effort for future bot CLI launches in that chat. Desktop sessions and already running tasks keep their own settings.
- `/queue` lists pending tasks. Add one with `/queue Check the report`. To add up to ten at a time, separate prompts with a line containing only `---`. A chat holds up to 30 tasks. `/dequeue 2` cancels pending item 2.
- `/later 30m Review the report`, `/later 2h Check tests` or `/later 2027-01-20 09:00 Check tests` schedules a single task in the PC's local time, up to 366 days ahead. The first eligible task starts on a scan when the chat is free. Offline tasks wait for the bot to return. Pending prompts stay locally in `schedule.sqlite`. Check the original chat after a forced shutdown before retrying a task marked as started.
- `/archive` and `/unarchive` require confirmation. Closing a linked Telegram topic as the owner also requests archival of an idle Codex thread. Reopening requests restoration for chats previously archived through this bot. Archiving directly in Desktop does not close Telegram topics. Cancel pending jobs first.

### Review work

- `/history` shows excerpts. `/search invoice` looks in this topic's chat or across local chats in private. Avoid sharing sensitive text even with filtering enabled.
- `/stats` displays available timings, token counts and the most recent reported limits. `/changes` lists edits recorded by Codex in the last turn. Shell edits may be missing. `/compare` sends the first PNG from each of the two latest tasks that have previews, oldest first. [Prepare previews](../README.md#previews-and-files).
- Enable file delivery for `/files`. Use the numbered buttons or `/file ID`. The default is `outputs`. To permit more, create `%LOCALAPPDATA%\CodexTelegramWindows\shared-projects.json` locally with an array of exact project roots such as `["C:/Projects/Demo"]`. Only supported file types up to 50 MB are offered. Hidden files, links and sensitive filenames are excluded. Review contents before granting access. Use `[]` to revert.

### Other CLIs and network

Install and sign in to [Claude Code](https://code.claude.com/docs/en/cli-reference) or [Gemini CLI](https://geminicli.com/docs/cli/session-management/) on Windows. The executable must be on the bot user's PATH. Restart the bot. Send `/claude Explain the test failure` or `/gemini Draft a plan` privately or in an empty topic. Continue with text in that topic or reply privately to a result. Use `/claude status`, `/claude stop`, `/gemini status` or `/gemini stop`. In private, a new prompt without a reply starts a separate conversation. The bot uses isolated folders, text-only Claude sessions and Gemini plan mode. These providers do not get Codex features such as file replies, model controls or schedules. The separate [notification hooks](forums.md) do not provide a resumable session.

Optional SOCKS fallback is disabled by default. Stop the bot. In `%LOCALAPPDATA%\CodexTelegramWindows\config.json` add the numeric property `"telegramSocksPort": 10808` inside the existing object, using your trusted local SOCKS5 port. Preserve other values and restart. The bot tries the alternate route on connection failures, prefers it for five minutes and keeps TLS checks. A timed-out write is not replayed immediately. Set the port to 0 to disable it.

## Русский

### Ответы и восстановление

- На обычный вопрос можно ответить в течение часа. Если ход уже завершился, ответ на ещё открытое уточнение может продолжить тот же чат. Новое задание, отмена или ответ на компьютере закрывают старый вопрос. Для разовых подтверждений доступа остаётся пять минут.
- Задачи бота, включая новый чат с переносом контекста, могут принять правку сразу без хука. Текст, фото и файлы можно передать сразу или позже. Для открытого в Desktop чата может потребоваться PostToolUse. Перед повторной отправкой неподтверждённой правки проверьте историю.
- После перезагрузки бот предложит продолжить прерванные задачи, которые видел до перезагрузки. Сначала проверьте состояние проекта. Очередь останется на паузе, пока прерывание не разрешено.

В карточке видны модель и уровень рассуждения, если они записаны в журнале. Процент показывает долю выполненных шагов. Без плана знак ≈ обозначает оценку по длительности прошлых задач. Прогноз времени зависит от темпа или истории задач. Счётчик учитывает правки за текущий запрос, записанные Codex. Изменения через терминал и внешние редакторы могут не попасть в статистику.

Отправьте `/tasks` в теме Codex или ответьте командой на результат в личке. В личке после команды можно указать ID из `/codex`. Для запуска заданий включите продолжение чатов. Все участники группы видят запрошенные файлы и фрагменты истории. Управляет ботом только владелец.

- В теме бот редактирует сообщение по мере появления публичных обновлений Codex. Пауза между проверками обычно составляет 3 секунды при активной работе и 5 секунд в ожидании. Посимвольной трансляции нет. Для лички есть `/live_on` и `/live_off`. Подключённая группа имеет приоритет.
- `/add Проверь также заголовок` добавляет сообщение в очередь Codex или запускает задание в свободном чате. `/stop` останавливает только процесс CLI, запущенный ботом. Остановить чужой процесс Desktop и отменить уже внесённые изменения так нельзя. `/repeat` повторяет последний текстовый запрос с подтверждением.
- `/model` задаёт модель и глубину рассуждения для следующих запусков CLI из бота. Настройки открытого окна Codex не меняются.
- `/queue` показывает очередь. `/queue Проверь отчёт` добавляет задачу. Разделяйте задания строкой `---`. За раз можно добавить до 10 заданий, в очереди одного чата до 30. `/dequeue 2` снимает с очереди задание номер 2.
- `/later 30m Проверь отчёт` или `/later 2027-01-20 09:00 Запусти тесты` запускает задачу один раз по часам ПК. Доступны минуты, часы и даты в пределах 366 дней. Текст очереди хранится локально в `schedule.sqlite`. Бот ждёт свободного чата. Если ПК был выключен, запуск переносится до включения. После аварийного завершения проверьте состояние начатой задачи перед повтором.
- `/archive` и `/unarchive` запрашивают подтверждение. Если владелец закрывает тему в Telegram, бот пытается архивировать свободный чат. При открытии темы восстанавливаются чаты, ранее архивированные через бота. Архивация из Desktop тему не закрывает. Сначала отмените отложенные задачи.
- `/history` показывает фрагменты диалога. `/search счёт` ищет в текущем чате, в личке по всем локальным чатам. `/stats` показывает время, расход токенов и последние доступные лимиты. `/changes` показывает зарегистрированные Codex правки последнего задания. Изменения через терминал могут отсутствовать. `/compare` отправляет по первому снимку из двух последних работ с превью в порядке от старой к новой.
- Для `/files` и `/file ID` включите отправку файлов. По умолчанию открыта папка `outputs`. Для просмотра проекта создайте на ПК `%LOCALAPPDATA%\CodexTelegramWindows\shared-projects.json` с массивом разрешённых папок, например `["C:/Projects/Demo"]`. Доступны разрешённые форматы до 50 МБ. Скрытые файлы, ссылки и чувствительные имена исключаются. Проверьте содержимое сами. Для отзыва доступа укажите `[]`.
- Для `/claude` и `/gemini` установите соответствующий CLI, войдите на ПК и перезапустите бота. Отправьте команду с текстом в пустой теме или в личке. Продолжайте в теме либо ответом на итог. Проверка и остановка через `/claude status`, `/claude stop`, `/gemini status` и `/gemini stop`. Для Claude доступны текстовые запросы, Gemini работает в режиме планирования. Уведомления из старых обработчиков не дают доступа к продолжению сеанса.
- Резервный прокси по умолчанию выключен. Остановите бота, добавьте в существующий объект `%LOCALAPPDATA%\CodexTelegramWindows\config.json` числовое поле `"telegramSocksPort": 10808` с портом доверенного локального SOCKS5 и запустите бота. При ошибке соединения бот переключится на другой маршрут на пять минут. Для отключения укажите 0.
