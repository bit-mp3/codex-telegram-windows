# ![Codex + Telegram](docs/wordmark.svg)

[English](README.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Deutsch](README.de.md) · **Français** · [Português (BR)](README.pt.md) · [Українська](README.uk.md)

[Sujets Telegram · Claude Code · Gemini CLI](docs/forums.md)

Recevez les résultats de Codex dans Telegram et suivez vos tâches depuis votre téléphone. Le bot lit toutes les conversations locales compatibles de votre profil. Utilisez-le uniquement pour les projets que vous pouvez partager sur Telegram.

## Windows · PowerShell

1. Ouvrez [@BotFather](https://t.me/BotFather), envoyez `/newbot` et choisissez un identifiant unique qui se termine par `bot`. Gardez le jeton secret. Ouvrez votre bot et appuyez sur **Démarrer**.
2. Sous Windows 10 ou 11, installez Python 3.10 ou une version ultérieure. Connectez-vous à Codex et terminez une tâche locale. Ouvrez PowerShell avec votre compte habituel.
3. Exécutez les commandes suivantes. Pour les réponses écrites uniquement, ignorez la ligne contenant `faster-whisper`.

```powershell
git clone https://github.com/bit-mp3/codex-telegram-windows.git
Set-Location codex-telegram-windows
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language fr
```

Collez le jeton dans le champ masqué. Dans les trois minutes, envoyez à votre bot en privé la ligne complète commençant par `/start`. Vérifiez le compte et confirmez avec `oui`. La touche Entrée laisse les options désactivées. Pour les messages vocaux, activez les réponses et le téléchargement de Whisper small (environ 500 Mo).

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Gardez la fenêtre ouverte. Essayez `/status` et `/active`. Répondez à une notification par écrit ou avec un message vocal de 2 minutes et 5 Mo maximum. Vérifiez la transcription locale et la conversation avant l’envoi. Le son et le texte transitent par Telegram. Utilisez `/lang fr` pour revenir au français. Ctrl+C arrête le bot.

## Envoyer des fichiers à Codex

Activez les réponses et attendez la fin de la tâche. Répondez à un résultat avec un fichier ou une photo. Indiquez la tâche en légende ou répondez à l’accusé de réception plus tard. Chaque album forme une seule demande, avec 10 fichiers de 20 Mo chacun au maximum. Les copies restent sur le PC jusqu’à leur suppression.

## Applications autorisées

Lancement à distance et affichage de la liste des applications ouvertes. Saisis 0 pour désactiver les deux fonctions (par défaut), 1 pour les applications sélectionnées ou 2 pour toutes les applications compatibles du menu Démarrer, y compris les ajouts futurs.

Utilise /apps nom pour rechercher une application et /open nom pour la lancer. Appuie sur l’étoile pour l’ajouter aux favoris ou la retirer.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\ConfigureApps.ps1 -Language fr
```

## Commandes

| Telegram | Commandes |
| --- | --- |
| `/menu` | Ouvrir le menu des chats, des applications, du PC et des réglages. |
| `/start` | Présentation et liste des commandes |
| `/help` | Guide des commandes et exemples |
| `/status` | État du PC et liste des commandes |
| `/updates` | Afficher la version. `/updates off` désactive la recherche de mises à jour et `/updates on` la réactive. |
| `/language` | Langue de l’interface |
| `/active` | Discussions actives, progression et temps restant estimé |
| `/codex` | Discussions récentes et identifiants. Envoyer avec /codex ID texte |
| `/voice` | Comment répondre par message vocal |
| `/preview` | Régler les aperçus ou voir les captures en réponse à un résultat |
| `/preview_on` | Envoyer les aperçus automatiquement |
| `/preview_off` | Envoyer les aperçus uniquement sur demande |
| `/apps` | Afficher ou rechercher les applications autorisées |
| `/open` | Lancer par nom, par exemple /open Chrome |
| `/favorites` | Applications favorites |
| `/running` | Applications en cours avec fenêtres visibles |
| `/screenshot` | Demander une capture d’écran à confirmer sur le PC |
| `/shutdown` | Éteindre le PC maintenant ou dans quelques minutes |
| `/reboot` | Redémarrer le PC maintenant ou programmer le redémarrage |
| `/cancel` | Annuler l’arrêt ou le redémarrage programmé |
