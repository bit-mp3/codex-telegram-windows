# ![Codex + Telegram](docs/wordmark.svg)

[English](README.md) · [Русский](README.ru.md) · **Español** · [Deutsch](README.de.md) · [Français](README.fr.md) · [Português (BR)](README.pt.md) · [Українська](README.uk.md)

[Temas de Telegram · Claude Code · Gemini CLI](docs/forums.md)

Recibe en Telegram un resumen de cada tarea local de Codex y consulta el progreso desde el móvil. El bot lee todos los chats locales compatibles de tu perfil. Úsalo solo con proyectos que puedas compartir por Telegram.

## Windows · PowerShell

1. Abre [@BotFather](https://t.me/BotFather), envía `/newbot` y elige un nombre de usuario único que termine en `bot`. Guarda el token en privado. Abre tu bot y pulsa **Iniciar**.
2. En Windows 10 u 11, instala Python 3.10 o posterior e inicia sesión en Codex. Completa una tarea local. Abre PowerShell con tu cuenta habitual.
3. Ejecuta los comandos siguientes. Para usar solo texto, omite la línea de `faster-whisper`.

```powershell
git clone https://github.com/bit-mp3/codex-telegram-windows.git
Set-Location codex-telegram-windows
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language es
```

Pega el token en el campo oculto. Envía al bot la línea completa de `/start` que aparece en el terminal antes de que pasen tres minutos. Confirma la cuenta con `sí`. Pulsa Intro para dejar desactivadas las opciones adicionales. Para usar la voz, activa las respuestas en el chat y la descarga de Whisper small (unos 500 MB).

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Deja abierta la ventana. Prueba `/status` y `/active`. Responde a una notificación con texto o con una nota de voz de hasta 2 minutos y 5 MB. Revisa la transcripción local y el chat antes de enviarla. El audio y el texto pasan por Telegram. Usa `/lang es` para volver al español. Pulsa Ctrl+C para detener el bot.

## Enviar archivos a Codex

Activa las respuestas y espera a que termine la tarea. Responde a un resultado con un archivo o foto. Escribe la tarea en el pie o responde después al aviso de recepción. Cada álbum se envía en una sola solicitud. Máximo 10 archivos de 20 MB cada uno. Las copias quedan en el PC hasta que las borres.

## Aplicaciones permitidas

Inicio remoto de aplicaciones y consulta de la lista de aplicaciones abiertas. Escribe 0 para desactivar ambas funciones (opción predeterminada), 1 para las aplicaciones seleccionadas o 2 para todas las aplicaciones compatibles del menú Inicio, incluidas las que se añadan en el futuro.

Busca con /apps nombre y abre con /open nombre. Toca la estrella para añadir o quitar una aplicación de favoritos.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\ConfigureApps.ps1 -Language es
```

## Comandos

| Telegram | Comandos |
| --- | --- |
| `/menu` | Abrir el menú de chats, aplicaciones, equipo y ajustes. |
| `/start` | Bienvenida y todos los comandos |
| `/help` | Guía y ejemplos |
| `/status` | Estado del PC y lista de comandos |
| `/updates` | Ver la versión. `/updates off` desactiva la búsqueda de actualizaciones y `/updates on` la reactiva. |
| `/language` | Idioma de la interfaz |
| `/active` | Chats activos, progreso y tiempo estimado |
| `/codex` | Chats recientes e ID. Envía con /codex ID texto |
| `/voice` | Cómo responder por voz |
| `/preview` | Ajustes de vista previa o capturas al responder al resultado |
| `/preview_on` | Enviar vistas previas automáticamente |
| `/preview_off` | Enviar vistas previas solo al solicitarlas |
| `/apps` | Ver o buscar aplicaciones permitidas |
| `/open` | Abrir por nombre, por ejemplo /open Chrome |
| `/favorites` | Aplicaciones favoritas |
| `/running` | Aplicaciones en ejecución con ventanas visibles |
| `/screenshot` | Solicitar una captura con aprobación en el PC |
| `/shutdown` | Apagar ahora o tras los minutos indicados |
| `/reboot` | Reiniciar ahora o con temporizador |
| `/cancel` | Cancelar el temporizador |
