# ![Codex + Telegram](docs/wordmark.svg)

[English](README.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Français](README.fr.md) · [Português (BR)](README.pt.md) · **Українська**

Отримуйте результати Codex у Telegram і стежте за роботою з телефона. Бот читає всі підтримувані локальні чати вашого профілю. Використовуйте його лише для проєктів, матеріали яких можна надсилати в Telegram.

## Windows · PowerShell

1. Відкрийте [@BotFather](https://t.me/BotFather), надішліть `/newbot` і виберіть унікальне ім’я користувача із закінченням `bot`. Зберігайте токен у таємниці. Відкрийте свого бота й натисніть **Розпочати**.
2. У Windows 10 або 11 встановіть Python 3.10 чи новіший. Увійдіть у Codex і завершіть одне локальне завдання. Відкрийте PowerShell зі звичайного облікового запису.
3. Виконайте наведені команди. Якщо потрібні лише текстові відповіді, пропустіть рядок із `faster-whisper`.

```powershell
git clone https://github.com/bit-mp3/codex-telegram-windows.git
Set-Location codex-telegram-windows
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language uk
```

Вставте токен у приховане поле. Протягом трьох хвилин надішліть боту в особистий чат повний рядок із `/start`. Перевірте обліковий запис і підтвердьте прив’язку словом `так`. Натисніть Enter, щоб залишити додаткові функції вимкненими. Для голосових повідомлень увімкніть продовження чатів і завантаження Whisper small (близько 500 МБ).

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Залиште вікно відкритим. Перевірте `/status` і `/active`. Дайте відповідь на сповіщення текстом або голосовим повідомленням до 2 хвилин і 5 МБ. Перевірте розпізнаний на ПК текст і чат перед надсиланням. Аудіо й текст проходять через Telegram. Для повернення до української введіть `/lang uk`. Щоб зупинити бота, натисніть Ctrl+C.

## Команди

| Telegram | Команди |
| --- | --- |
| `/start` | Знайомство з ботом і всі команди |
| `/help` | Довідка та приклади команд |
| `/status` | Стан ПК і список команд |
| `/language` | Мова інтерфейсу |
| `/active` | Активні чати, перебіг роботи й орієнтовний час |
| `/codex` | Нещодавні чати та їхні ID. Формат /codex ID текст |
| `/voice` | Як відповісти голосом |
| `/preview` | Налаштування попереднього перегляду або знімки у відповідь на результат |
| `/preview_on` | Надсилати знімки автоматично |
| `/preview_off` | Надсилати знімки лише на запит |
| `/screenshot` | Запросити знімок екрана з підтвердженням на ПК |
| `/shutdown` | Вимкнути ПК зараз або через вказану кількість хвилин |
| `/reboot` | Перезавантажити ПК зараз або за таймером |
| `/cancel` | Скасувати таймер живлення |
