# Telegram topics and completion hooks

[English](../README.md) · [Русский](../README.ru.md) · [Español](../README.es.md) · [Deutsch](../README.de.md) · [Français](../README.fr.md) · [Português (BR)](../README.pt.md) · [Українська](../README.uk.md)

[JSON · Claude Code · Gemini CLI](#claude-code-gemini-cli-and-custom-apps)

1. [Pair in private](../README.md). If necessary, enable group invitations with `/setjoingroups` in BotFather. Privacy mode can stay on.
2. Enable topics in a dedicated private supergroup. Both you and the bot must be administrators. Give the bot [Manage Topics](https://core.telegram.org/bots/api#createforumtopic) and permission to post messages and media.
3. Send `/forum@YourBotName` in the group as yourself. Verify the group name and ID privately and confirm within five minutes. One group at a time.
4. Start a task. New activity creates a topic per conversation. Long tasks have an editable progress message. Short tasks may only produce a result. Topics survive restarts. No historical import.
5. In private, `/forum` shows status and `/forum_off` restores private delivery. Existing topics and their contents remain.

**Everyone in the group can read new notifications from all connected chats**, including titles, progress, questions, results, previews, files and voice drafts when enabled. Only the paired owner can reply to a Codex result with text, voice, attachments or `/preview`, select an answer or start a fresh chat from a context warning. Existing feature switches apply. Computer controls, account limits, Windows alerts and global settings stay private. Failed topic delivery is retried without a private copy.

### Writing in a topic

The paired owner can send plain text directly in a linked Codex topic. In a new topic, send the first prompt as text and choose a model from the buttons within 15 minutes. Restarting the bot clears unconfirmed prompts. A confirmed task uses its own folder under `Documents/Codex/Telegram`. Further messages go to that same conversation. Chat continuation must be enabled.

## Настройка

1. [Подключите бота в личке](../README.ru.md). Если приглашения запрещены, включите их в BotFather через `/setjoingroups`.
2. Создайте закрытую супергруппу с темами. Вы и бот должны быть администраторами. Разрешите боту управлять темами и публиковать сообщения и медиа.
3. От своего имени отправьте в группе `/forum@ИмяБота` с настоящим именем бота. В личке сверьте название и ID группы и подтвердите за пять минут. Одновременно работает одна группа.
4. Запустите задачу. Бот создаст тему при первом новом событии чата. В долгих задачах прогресс обновляется в одном сообщении. Для короткой задачи может сразу прийти результат. История не переносится.
5. В личке `/forum` показывает состояние, `/forum_off` возвращает уведомления в личку. Старые темы и сообщения остаются в группе.

**Все участники увидят новые уведомления всех подключённых чатов**, включая вопросы, результаты, файлы, превью и расшифровки голоса. Только владелец может отвечать на результат Codex текстом, голосом, вложениями или командой `/preview`, нажимать кнопки вопросов и продолжать работу из предупреждения об остатке контекста. Действуют настройки бота. Управление ПК, общие лимиты, оповещения Windows и настройки остаются в личке. При сбое бот повторяет отправку в тему без копии в личке.

### Как писать в тему

Владелец может писать прямо в связанную тему Codex. Чтобы начать новый чат, создайте тему, отправьте первое задание текстом и выберите модель кнопкой в течение 15 минут. Перезапуск бота сбрасывает неподтверждённые запросы. Для работы создаётся отдельная папка в `Documents/Codex/Telegram`. Следующие сообщения продолжат тот же чат. В настройках нужно включить продолжение чатов.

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
