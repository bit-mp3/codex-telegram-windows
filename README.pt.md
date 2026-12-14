# ![Codex + Telegram](docs/wordmark.svg)

[English](README.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Français](README.fr.md) · **Português (BR)** · [Українська](README.uk.md)

[Tópicos do Telegram · Claude Code · Gemini CLI](docs/forums.md)

Receba os resultados do Codex no Telegram e acompanhe o progresso pelo celular. O bot lê todas as conversas locais compatíveis do seu perfil. Use apenas em projetos que você pode compartilhar pelo Telegram.

## Windows · PowerShell

1. Abra [@BotFather](https://t.me/BotFather), envie `/newbot` e escolha um nome de usuário exclusivo que termine em `bot`. Guarde o token em segredo. Abra seu bot e toque em **Iniciar**.
2. No Windows 10 ou 11, instale o Python 3.10 ou mais recente. Entre no Codex e conclua uma tarefa local. Abra o PowerShell com sua conta habitual.
3. Execute os comandos abaixo. Se preferir usar apenas texto, pule a linha com `faster-whisper`.

```powershell
git clone https://github.com/bit-mp3/codex-telegram-windows.git
Set-Location codex-telegram-windows
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language pt
```

Cole o token no campo oculto. Em até três minutos, envie ao bot a linha completa com `/start` em uma conversa privada. Confira a conta e confirme com `sim`. Pressione Enter para deixar os recursos opcionais desativados. Para usar áudio, ative as respostas e o download do Whisper small (cerca de 500 MB).

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Deixe a janela aberta. Teste `/status` e `/active`. Responda a uma notificação com texto ou uma mensagem de voz de até 2 minutos e 5 MB. Confira a transcrição local e a conversa antes de enviar. O áudio e o texto passam pelo Telegram. Use `/lang pt` para voltar ao português. Pressione Ctrl+C para parar o bot.

## Enviar arquivos ao Codex

Ative as respostas e aguarde o fim da tarefa. Responda a um resultado com um arquivo ou uma foto. Escreva o pedido na legenda ou responda depois à confirmação de recebimento. Cada álbum vira uma única solicitação com até 10 arquivos de 20 MB cada. As cópias ficam no PC até você apagá-las.

## Aplicativos permitidos

Abertura remota e listagem de aplicativos abertos. Digite 0 para desativar as duas funções (padrão), 1 para os aplicativos selecionados ou 2 para todos os aplicativos compatíveis do menu Iniciar, inclusive os adicionados no futuro.

Use /apps nome para pesquisar e /open nome para abrir. Toque na estrela para adicionar ou remover um favorito.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\ConfigureApps.ps1 -Language pt
```

## Comandos

| Telegram | Comandos |
| --- | --- |
| `/menu` | Abrir o menu de conversas, aplicativos, computador e configurações. |
| `/start` | Boas-vindas e lista de comandos |
| `/help` | Guia de comandos e exemplos |
| `/status` | Estado do PC e lista de comandos |
| `/updates` | Ver a versão. `/updates off` desativa a verificação de atualizações e `/updates on` a reativa. |
| `/language` | Idioma da interface |
| `/active` | Chats ativos, progresso e previsão de término |
| `/codex` | Chats recentes e IDs. Envie mensagens com /codex ID texto |
| `/voice` | Como responder por áudio |
| `/preview` | Ver ajustes de prévia ou receber imagens ao responder a um resultado |
| `/preview_on` | Enviar prévias automaticamente |
| `/preview_off` | Enviar prévias apenas quando solicitado |
| `/apps` | Listar ou buscar aplicativos permitidos |
| `/open` | Abrir pelo nome, por exemplo /open Chrome |
| `/favorites` | Aplicativos favoritos |
| `/running` | Aplicativos em execução com janelas visíveis |
| `/screenshot` | Solicitar uma captura de tela com confirmação no PC |
| `/shutdown` | Desligar o PC agora ou após o número de minutos indicado |
| `/reboot` | Reiniciar o PC agora ou agendar a reinicialização |
| `/cancel` | Cancelar o agendamento de desligamento ou reinicialização |
