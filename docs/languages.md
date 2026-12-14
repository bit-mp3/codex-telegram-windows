# Codex + Telegram

[Русский](../README.md) · [English](#english) · [Español](#español)

## English

This personal Windows bot reads local Codex sessions and sends chat titles, short results and question alerts to your private Telegram chat. Only use it with projects you may share on Telegram.

1. Open [@BotFather](https://t.me/BotFather), send `/newbot`, choose a name and a unique username ending in `bot`. Keep the token private. Open your new bot and tap **Start**.
2. On Windows, install Python 3.10+ and sign in to Codex. Clone this repository and open PowerShell in its root. Use your normal Windows account.
3. Run the following commands. Skip the faster-whisper line if you only need text.

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language en
```

Paste the token at the hidden prompt. Send the exact `/start` line from the terminal to your bot within three minutes. Verify the bot and confirm the pairing. Chat replies, file delivery, Windows alerts and power requests are optional. Voice replies require chat continuation and a one-time download of Whisper small (about 500 MB).

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Keep the terminal open. Try `/active`, `/codex` and `/language`. Reply to a completion notification with a Telegram voice note (up to 120 seconds and 5 MB). Speech recognition runs on your PC. Review the transcript and target chat, then tap **Send** within five minutes. The voice note and transcript pass through Telegram. The confirmed text is sent to Codex in read-only mode. Interface language and speech detection are independent. Press Ctrl+C to stop.

## Español

Este bot personal para Windows lee las sesiones locales de Codex y envía títulos de chats, resúmenes y avisos de preguntas a tu chat privado de Telegram. Úsalo solo con proyectos que puedas compartir en Telegram.

1. Abre [@BotFather](https://t.me/BotFather), envía `/newbot` y elige un nombre y un usuario único que termine en `bot`. Guarda el token en privado. Abre tu bot y pulsa **Iniciar**.
2. En Windows, instala Python 3.10 o posterior e inicia sesión en Codex. Clona el repositorio y abre PowerShell en su carpeta con tu cuenta habitual.
3. Ejecuta los comandos siguientes. Si solo quieres texto, omite la línea de faster-whisper.

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language es
```

Pega el token cuando se solicite. Envía al bot la línea completa de `/start` que aparece en el terminal antes de que pasen tres minutos. Comprueba el nombre del bot y confirma la vinculación. Las respuestas, el envío de archivos, los avisos de Windows y las solicitudes de apagado son opcionales. Para usar la voz, activa las respuestas en el chat y descarga Whisper small una vez (unos 500 MB).

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Deja abierta la ventana. Prueba `/active`, `/codex` y `/language`. Responde a una notificación de finalización con una nota de voz de Telegram (hasta 120 segundos y 5 MB). El reconocimiento se realiza en tu PC. Revisa la transcripción y el chat de destino y pulsa **Enviar** en cinco minutos. La grabación y la transcripción pasan por Telegram. El texto confirmado llega a Codex en modo de solo lectura. El idioma de la voz se detecta independientemente del idioma del menú. Pulsa Ctrl+C para detener el bot.
