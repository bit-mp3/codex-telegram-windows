# Telegram topics and completion hooks

[English](../README.md) · [Русский](../README.ru.md) · [Español](../README.es.md) · [Deutsch](../README.de.md) · [Français](../README.fr.md) · [Português (BR)](../README.pt.md) · [Українська](../README.uk.md)

[JSON · Claude Code · Gemini CLI](#claude-code-gemini-cli-and-custom-apps)

1. [Pair in private](../README.md). If necessary, enable group invitations with `/setjoingroups` in BotFather. Privacy mode can stay on.
2. Enable topics in a dedicated private supergroup. Both you and the bot must be administrators. Give the bot [Manage Topics](https://core.telegram.org/bots/api#createforumtopic) and permission to post messages and media.
3. Send `/forum@YourBotName` in the group as yourself. Verify the group name and ID privately and confirm within five minutes. One group at a time.
4. Start a task. New activity creates a topic per conversation. Long tasks have an editable progress message. Short tasks may only produce a result. Topics survive restarts. No historical import.
5. In private, `/forum` shows status and `/forum_off` restores private delivery. Existing topics and their contents remain.

**Everyone in the group can read new notifications from all connected chats**, including titles, progress, questions, results, previews, files and voice drafts when enabled. Only the paired owner can reply to a Codex result with text, voice, attachments or `/preview`, select an answer or start a fresh chat from a context warning. Existing feature switches apply. Computer controls, account limits, Windows alerts and global settings stay private by default. Failed topic delivery is retried without a private copy.

### Control room

After connecting a private group with only the owner and bot, send `/control_on` **privately**. Open `/menu` in any topic. Global alerts go to the general topic, which you can rename in Telegram. The bot checks membership and admin rights before routing controls and global alerts. If verification fails, account and PC alerts return to private delivery. Conversation topics still receive results. Previous posts remain visible, so keep the group private. Send `/control_off` privately to disable this mode without disconnecting topics.

### Writing in a topic

The paired owner can send plain text directly in a linked Codex topic. In a new topic, send the first prompt as text and choose a model from the buttons within 15 minutes. Restarting the bot clears unconfirmed prompts. By default a confirmed task uses its own folder under `Documents/Codex/Telegram`. Further messages go to that same conversation. Chat continuation must be enabled.

### Names, status and linking

- In a new topic, choose `/project` before sending the first task to allow edits in a recent project instead of the default folder. Confirm only a directory you trust. Use `/tree` to browse the selected directory. `/read` and `/diff` open the picker for supported text files. Check the recipient before sharing code.
- To continue an existing chat, send `/attach` or `/attach invoice` in an empty topic. The picker shows matching unlinked chats among the 100 most recent local conversations for five minutes. It cannot replace another binding or a pending model selection. Use `/fork Name` in a linked topic to start a separate conversation with the parent context. In private, reply to the fork card to continue. A fork shares the project directory.
- Telegram creation and rename events synchronize the name with Codex in your private control group. When an old topic has no recorded title, the next task can adopt the Codex name in the private control group. Use `/rename Invoice export` to set both names or `/topicstatus on` inside the topic to adopt the Codex title. The bot keeps the numeric job folder for file compatibility.
- 🟢 Working · 🟡 Waiting for an answer · ⏳ No recent activity · ⏸ Paused · ⏹ Stopped · ✅ Done · 🔴 Error. Percentages can be estimates. While working, the percentage in the title refreshes at most once a minute. Telegram can delay updates. After ten minutes of inactivity or a pending long-running question, check `/active`. Silence alone does not mean a crash. `/topicstatus off` restores the base names gradually and disables delay reminders.
- `/mirror on` copies future desktop prompts to linked topics, where other readers may see personal content. Keep it off for sensitive projects. `/mirror off` stops new copies. Previously sent messages remain. Supported one-time decisions for bot tasks require `/approvals on` in private chat. Neither setting grants Windows or macOS permissions.

## Настройка

1. [Подключите бота в личке](../README.ru.md). Если приглашения запрещены, включите их в BotFather через `/setjoingroups`.
2. Создайте закрытую супергруппу с темами. Вы и бот должны быть администраторами. Разрешите боту управлять темами и публиковать сообщения и медиа.
3. От своего имени отправьте в группе `/forum@ИмяБота` с настоящим именем бота. В личке сверьте название и ID группы и подтвердите за пять минут. Одновременно работает одна группа.
4. Запустите задачу. Бот создаст тему при первом новом событии чата. В долгих задачах прогресс обновляется в одном сообщении. Для короткой задачи может сразу прийти результат. История не переносится.
5. В личке `/forum` показывает состояние, `/forum_off` возвращает уведомления в личку. Старые темы и сообщения остаются в группе.

**Все участники увидят новые уведомления всех подключённых чатов**, включая вопросы, результаты, файлы, превью и расшифровки голоса. Только владелец может отвечать на результат Codex текстом, голосом, вложениями или командой `/preview`, нажимать кнопки вопросов и продолжать работу из предупреждения об остатке контекста. Действуют настройки бота. Управление ПК, общие лимиты, оповещения Windows и настройки по умолчанию остаются в личке. При сбое бот повторяет отправку в тему без копии в личке.

### Как писать в тему

Владелец может писать прямо в связанную тему Codex. Чтобы начать новый чат, создайте тему, отправьте первое задание текстом и выберите модель кнопкой в течение 15 минут. Перезапуск бота сбрасывает неподтверждённые запросы. По умолчанию для работы создаётся отдельная папка в `Documents/Codex/Telegram`. Следующие сообщения продолжат тот же чат. В настройках нужно включить продолжение чатов.

### Названия, статусы и привязка

- Чтобы первое задание могло менять файлы в существующем проекте, перед отправкой текста выполните `/project` и подтвердите выбор папки. Выбирайте только доверенный каталог. `/tree` показывает содержимое папки. `/read` и `/diff` предлагают выбрать поддерживаемый текстовый файл. Перед отправкой кода проверьте, кому он будет виден.
- Чтобы продолжить существующий чат, отправьте в пустой теме `/attach` или `/attach смета`. Бот найдёт среди ста последних локальных чатов подходящие без привязки. Кнопки работают пять минут. Заменить существующую привязку или обойти выбор модели нельзя. В связанной теме `/fork Имя` создаёт отдельную беседу с контекстом родителя. В личке продолжайте ответом на карточку. Папка проекта у обеих бесед общая.
- В закрытой группе управления бот переносит название новой темы в Codex и синхронизирует переименования. Если у старой темы название не сохранено, задайте его командой `/rename Расчёт сметы` или отправьте `/topicstatus on` в самой теме, чтобы взять название из Codex. Числовое имя рабочей папки сохраняется для совместимости.
- 🟢 В работе · 🟡 Ждёт ответа · ⏳ Давно нет событий · ⏸ Пауза · ⏹ Остановлено · ✅ Готово · 🔴 Ошибка. Процент может быть приблизительным. Во время работы процент в названии обновляется не чаще раза в минуту. Telegram может задерживать изменения. Через десять минут без событий или при долгом ожидании ответа проверьте `/active`. Отсутствие событий само по себе не означает сбой. `/topicstatus off` постепенно убирает метки и отключает напоминания о задержках.
- `/mirror on` копирует новые запросы с компьютера в связанные темы. Их смогут прочитать другие участники с доступом к темам. Для личных проектов оставьте копирование выключенным. `/mirror off` остановит отправку новых копий. Старые сообщения останутся. Для разовых решений по поддерживаемым запросам заданий бота включите `/approvals on` в личке. Обе настройки сохраняют действующие ограничения Windows и macOS.

## Claude Code, Gemini CLI and custom apps

Optional, one-way completion summaries. Replace `C:/Bot` with the installation directory. Merge the relevant entry into existing settings and restart the CLI. Remove that entry to stop notifications. Run under the same Windows account as the bridge.

Подключение по желанию. Это краткие уведомления о завершении без управления чатом. Замените `C:/Bot` на путь установки, добавьте соответствующую запись в существующие настройки и перезапустите CLI. Чтобы отключить уведомления, уберите добавленную запись. Используйте ту же учётную запись Windows, под которой работает мост.

[Claude Code Stop](https://code.claude.com/docs/en/hooks#stop) · `~/.claude/settings.json`

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "python -B \"C:/Bot/assistant_events.py\" claude"
          }
        ]
      }
    ]
  }
}
```

[Gemini CLI AfterAgent](https://geminicli.com/docs/hooks/reference/#afteragent) · `~/.gemini/settings.json`

```json
{
  "hooks": {
    "AfterAgent": [
      {
        "hooks": [
          {
            "name": "telegram-result",
            "type": "command",
            "command": "python -B \"C:/Bot/assistant_events.py\" gemini"
          }
        ]
      }
    ]
  }
}
```

Other applications can pass a UTF-8 JSON object to `python -B "C:/Bot/assistant_events.py" custom` via stdin. Use a stable session ID prefixed by your application name.

```json
{
  "session_id": "editor:123",
  "title": "Editor",
  "result": "Build completed"
}
```

Summaries are stored locally under `%LOCALAPPDATA%/CodexTelegramWindows/assistant-events`. Only the last seven days are scanned. Older files remain on disk. Keep secrets out of results. Hooks ignore prompts, commands and attachment paths.
