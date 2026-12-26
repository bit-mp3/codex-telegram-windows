# ![Codex ⇄ Telegram pour Windows et macOS](docs/wordmark.svg)

[English](README.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Deutsch](README.de.md) · **Français** · [Português (BR)](README.pt.md) · [Українська](README.uk.md)

| Windows | macOS |
| :---: | :---: |
| [**Téléchargement ZIP**](https://github.com/bit-mp3/codex-telegram-windows/releases/download/v0.19.0/codex-telegram-windows-v0.19.0.zip) · [**Guide**](#installation) | [**Téléchargement ZIP**](https://github.com/bit-mp3/codex-telegram-windows/releases/download/v0.19.0/CodexTelegram-macOS-v0.19.0.zip) · [**Guide**](docs/macos.md#install) |
| PowerShell 5.1 · Python 3.10+ | PowerShell 7.4+ · Python 3.10+ |

Chaque utilisateur saisit son propre jeton BotFather à la première installation.

> Au premier lancement, sélectionnez les commandes dans Telegram. Modifiez-les avec `/commands`. Les autorisations du système restent inchangées.

[![Windows tests](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/test.yml/badge.svg)](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/test.yml)
[![macOS tests](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/macos.yml/badge.svg)](https://github.com/bit-mp3/codex-telegram-windows/actions/workflows/macos.yml)

**Suivez les tâches de Codex depuis votre téléphone.** Le bot vous prévient dans Telegram quand une tâche se termine. Répondez à un résultat, envoyez un fichier ou consacrez un sujet de groupe à chaque conversation. Claude Code et Gemini CLI peuvent aussi envoyer un résumé en fin de tâche.

[Installation](#installation) · [Commandes](#commandes) · [Sujets de groupe](#sujets-de-groupe) · [Claude et Gemini](#claude-code-et-gemini-cli) · [Dépannage](#dépannage)

### Exemple de tâche en cours

> 🟢 **Panier mobile** · GPT-6.3 Astra · High<br>
> `▰▰▰▰▰▰▰▰▱▱` **80%** · 04:32 · ~2 min<br>
> Je vérifie le paiement sur un petit écran.<br>
> 📁 7 fichiers modifiés · `+342 / −128`
>
> `➕ Ajouter` `🛑 Arrêter`<br>
> `📊 Statistiques` `👁 Aperçu`

**🎛 Tableau de bord** · Après association, choisissez un groupe ou restez en privé. Envoyez `/forum` dans un groupe avec sujets puis confirmez en privé. Si vous êtes seul avec le bot dans un groupe privé, envoyez `/control_on` en privé. Ouvrez `/menu` dans chaque sujet. Pour les tâches, le bot utilise la conversation associée ou vous propose de la choisir. Les alertes arrivent dans le sujet général. Revenez avec `/control_off` en privé.

> [!IMPORTANT]
> Le bot lit **toutes les conversations locales compatibles de votre profil Codex**. Telegram peut recevoir les titres, des extraits, des questions et les fichiers autorisés. Utilisez un bot dédié et commencez en privé. Gardez le jeton du bot secret. Dans un groupe associé, tous les membres voient les nouvelles notifications.

## Pause et mises à jour

Dans un nouveau sujet, envoie le premier message puis choisis le modèle et le niveau de raisonnement. ★ indique la valeur par défaut. /model modifie les prochaines demandes.

/pause interrompt une tâche lancée par le bot. /paused affiche les tâches en pause. /resume reprend avec une nouvelle demande dans la même discussion. Après une panne, le bot signale l’interruption dès sa reconnexion.

Progression en privé · `/live_on` · `/live_off`.

Écrivez dans le sujet, répondez à un message ou utilisez `/add`. **Envoyer maintenant** complète la tâche du bot en cours. **Envoyer plus tard** place le texte en attente. En cas de déconnexion, réessayez dans les 15 minutes. Les tâches lancées dans Codex nécessitent le [hook de bureau](docs/results.md#desktop-hook) et reçoivent le texte au prochain appel d’outil. Vérifiez la connexion avec `/hooks`.

Dépliez les réponses longues dans Telegram. Les réponses très longues arrivent sous forme de fichier texte ou de messages liés dans le même sujet.

Mets à jour les anciennes versions manuellement une fois. À partir de v0.13.0, utilise /updates puis Installer. Le bot vérifie le SHA-256 du ZIP GitHub, sauvegarde les fichiers, teste le démarrage et redémarre. Lance-le sans droits administrateur.

## Installation

Prévoyez Windows 10 ou 11, Windows PowerShell 5.1, `curl.exe`, [Python 3.10 ou version ultérieure](https://www.python.org/downloads/windows/) et [Codex](https://developers.openai.com/codex/). Terminez une tâche locale avant de commencer. Pour poursuivre ou créer des conversations, connectez-vous à [Codex CLI](https://developers.openai.com/codex/cli/) avec le même compte.

### 1. Créer le bot

Ouvrez [@BotFather](https://t.me/BotFather), envoyez `/newbot` puis choisissez un nom et un identifiant unique se terminant par `bot`. Ouvrez votre bot et appuyez sur **Démarrer**. Réservez le jeton au champ de saisie masqué sur votre PC.

### 2. Préparer Windows

Ouvrez PowerShell avec votre compte habituel. Si vous utilisez [l’archive ZIP](https://github.com/bit-mp3/codex-telegram-windows/archive/refs/heads/main.zip), ouvrez le dossier décompressé et passez les deux premières commandes.

```powershell
git clone https://github.com/bit-mp3/codex-telegram-windows.git
Set-Location codex-telegram-windows
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install Pillow
```

Pour répondre par message vocal, installez aussi ce paquet avant de configurer le bot.

```powershell
.\.venv\Scripts\python.exe -m pip install faster-whisper==1.2.1
```

### 3. Associer Telegram

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Setup.ps1 -PythonPath .\.venv\Scripts\python.exe -Language fr
```

Saisissez le jeton dans le champ masqué. Dans les trois minutes, envoyez au bot en privé la ligne complète `/start <code>` affichée à l’écran. Vérifiez le nom du bot et l’identifiant du compte, puis confirmez avec `oui` dans PowerShell. Appuyez sur Entrée pour laisser une option désactivée.

| Option | Effet |
| --- | --- |
| Reprise des conversations | Permet d’écrire dans une conversation au repos ou de créer une tâche dans un sujet. Les conversations existantes reprennent en lecture seule. |
| Envoi de fichiers | Transmet automatiquement les fichiers admissibles du dossier `outputs` liés dans le résultat. |
| Alertes Windows | Signale les demandes du contrôle de compte d’utilisateur et certaines boîtes de dialogue avec le nom de l’application. Accordez les autorisations sur le PC. |
| Alimentation | Permet de demander un arrêt ou un redémarrage. Confirmez dans Telegram et sur le PC. |
| Messages vocaux | Nécessite la reprise des conversations. Le premier téléchargement de Whisper small pour la transcription locale pèse environ 500 Mo. |

Choisissez ensuite les [applications autorisées](#applications-windows). Les réglages et le jeton protégé par votre compte Windows se trouvent dans `%LOCALAPPDATA%\CodexTelegramWindows`.

### 4. Démarrer et vérifier

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Bot.ps1
```

Gardez la fenêtre ouverte et le PC éveillé. Envoyez `/status` puis lancez une courte tâche locale. Le bot consulte normalement les journaux toutes les 3-5 secondes. Au premier démarrage, il ignore les résultats antérieurs. Utilisez **Ctrl+C** pour l’arrêter.

## Projets et sujets

Dans un nouveau sujet, ouvrez `/projects` ou `/project` et choisissez un dossier récent. Confirmez uniquement si la première tâche peut le modifier. Avec accès aux fichiers, `/tree` affiche les dossiers, `/read` le texte et `/diff` les écarts avec Git HEAD.

Envoyez `/attach` dans un sujet vide pour associer une conversation libre. `/rename Nom` modifie les deux titres. `/topicstatus off` masque les indicateurs et désactive les alertes de retard. Réactivez-les avec `/topicstatus on`.

Le titre du sujet affiche une icône d’état. Le pourcentage figure sur la carte de progression. Vous avez une heure pour répondre à une question ordinaire. Une nouvelle tâche ou une annulation clôt la question précédente. Les autorisations ponctuelles expirent après cinq minutes.

`/fork Nom` crée une branche de la conversation dans un nouveau sujet. `/plan on` active la planification pour les prochaines tâches compatibles et `/plan off` la désactive. `/goal` affiche l’objectif. Ajoutez un objectif ou `pause`, `resume`, `clear`. Confirmez `/compact` pour résumer le contexte. Ces fonctions dépendent de la version expérimentale de Codex App Server.

`/agents` détecte les outils compatibles, `/usage` affiche les limites et le contexte disponibles, `/doctor` vérifie les composants. Connectez-vous aux outils sur l’ordinateur.

**Options désactivées par défaut.** Dans le groupe privé de contrôle, `/mirror on` copie les nouvelles demandes saisies sur l’ordinateur dans les sujets associés. Toute personne ayant accès aux sujets peut les lire. `/mirror off` arrête la copie. En privé uniquement, `/approvals on` active les autorisations ponctuelles pour les demandes Codex compatibles des tâches du bot. Désactivez-les avec `/approvals off`. Les confirmations système restent sur l’ordinateur.

## Commandes

Utilisez ces commandes en privé. Pour associer un groupe, envoyez aussi `/forum` dans le groupe.

| Commande | Fonction |
| --- | --- |
| `/menu` | Ouvrir le menu à boutons colorés pour les tâches, les applications, le PC et les réglages. |
| `/start`, `/help`, `/status` | Consulter la présentation, l’aide ou l’état du PC avec la liste des commandes. |
| `/language`, `/lang fr` | Choisir une langue ou passer directement au français. Le choix reste enregistré. |
| `/updates` | Afficher la version. `/updates off` et `/updates on` désactivent et réactivent la recherche de mises à jour. |
| `/forum`, `/forum_off` | Associer un groupe, vérifier la liaison ou rétablir les notifications privées. |
| `/active`, `/progress` | Voir les tâches en cours. **Actualiser** met à jour le même message. |
| `/codex` | Afficher les dernières conversations et leurs identifiants. Envoyer une tâche avec `/codex ID texte`. |
| `/voice` | Voir comment répondre par message vocal. |
| `/preview` | Vérifier les réglages ou demander les images en réponse à un résultat. |
| `/preview_on`, `/preview_off` | Recevoir les aperçus automatiquement ou sur demande. |
| `/apps`, `/apps Chrome` | Parcourir les applications autorisées ou en rechercher une. |
| `/open Chrome` | Lancer une application par son nom. |
| `/favorites`, `/running` | Voir les favoris ou les applications autorisées avec une fenêtre visible. |
| `/screenshot` | Sélectionner une zone sur le PC avec **Win+Maj+S**, coller avec **Ctrl+V**, vérifier et envoyer. |
| `/shutdown 30`, `/reboot 10` | Demander un arrêt dans 30 minutes ou un redémarrage dans 10 minutes. Sans délai, la confirmation est immédiate. |
| `/cancel` | Annuler l’arrêt ou le redémarrage programmé. |

## Sujets de groupe

1. Créez un supergroupe privé et activez les sujets. Au besoin, autorisez les invitations aux groupes via `/setjoingroups` dans BotFather. Le mode confidentialité peut rester actif.
2. Vous et le bot devez être administrateurs. Autorisez le bot à gérer les sujets et à publier des messages et des médias.
3. Envoyez `/forum@NomDuBot` dans le groupe avec votre identité personnelle. Vérifiez en privé le nom et l’identifiant du groupe, puis confirmez dans les cinq minutes.
4. Dès la prochaine activité, le bot crée un sujet par conversation. Pour les tâches longues, il actualise le même message. Les résultats, questions, alertes de contexte, fichiers et aperçus arrivent dans ce sujet sans copie privée. Seul le compte associé peut piloter les tâches. Les membres voient aussi les transcriptions en attente de validation.
5. Écrivez directement dans un sujet lié à Codex. Pour **créer une conversation**, ouvrez un nouveau sujet et envoyez une première consigne écrite. Choisissez un modèle dans les 15 minutes. Un redémarrage du bot efface les demandes non confirmées. Par défaut, la première tâche peut écrire dans un dossier dédié sous `Documents\Codex\Telegram`. Les messages suivants reprennent cette conversation en lecture seule.

Un seul groupe peut être associé à la fois. Les anciennes conversations ne sont pas importées automatiquement. En privé, `/forum_off` conserve les sujets et leurs messages dans le groupe. Les commandes du PC, les alertes Windows, les limites du compte et les réglages généraux restent privés par défaut.

## Résultats et réponses

**Progression et limites.** `/active` indique le temps écoulé et la dernière mise à jour. Le pourcentage repose sur les étapes du plan signalées par Codex. L’estimation de la durée restante dépend des données disponibles. Si les journaux le permettent, le bot signale séparément les seuils de moins de 5 % de contexte ou de quota du compte. Avec la reprise activée, l’alerte de contexte permet de commencer une nouvelle conversation en lecture seule dans le même dossier. Elle reprend des extraits des trois dernières demandes et des deux derniers résultats au maximum. Le bot attend jusqu’à une heure que la tâche en cours se termine.

**Texte et voix.** Attendez la fin de la tâche. Répondez au résultat par écrit ou avec un message vocal de deux minutes et 5 Mo maximum. Vérifiez la transcription locale et la conversation cible, puis confirmez dans les cinq minutes. Le son et le texte transitent par Telegram.

**Fichiers vers Codex.** Activez la reprise des conversations et répondez à un résultat, un aperçu ou un fichier. Envoyez jusqu’à dix documents, photos, vidéos ou fichiers audio de 20 Mo chacun. Un album forme une seule demande. Les légendes peuvent totaliser 4096 caractères. Sans légende, vous pouvez répondre plus tard à l’accusé de réception. Les fichiers restent dans `%LOCALAPPDATA%\CodexTelegramWindows\codex-jobs\inbox`. Les formats inconnus ou exécutables reçoivent le suffixe `.bin`. L’envoi des fichiers vers Telegram est une option distincte.

**Résultats de Codex.** Le résumé prend en charge les liens, les tableaux, les galeries et les fichiers. Si Telegram refuse le format combiné, le bot tente des envois séparés. Pour les tâches visuelles, ajoutez ces consignes au fichier `AGENTS.md` du projet en adaptant les chemins.

```text
Commence la réponse finale par un résumé bref sans données sensibles.
Enregistre uniquement des PNG vérifiés du résultat. Obtiens le premier chemin dans PowerShell avec
& "C:\Bot\.venv\Scripts\python.exe" "C:\Bot\codex_bridge.py" --preview-path
Ajoute un nombre de 2 à 10 pour les autres vues. Ignore les chemins indisponibles.
Ne capture ni les autres fenêtres ni le bureau entier.
Place les fichiers terminés destinés à Telegram dans le dossier outputs du projet.
Dans la réponse finale, crée un lien vers le chemin local absolu de chaque fichier.
Garde les brouillons et les données sensibles hors du dossier outputs.
```

L’envoi automatique concerne les fichiers créés ou modifiés pendant la tâche, dans la limite de 50 Mo par fichier.

**Questions.** Choisissez un bouton ou répondez librement par écrit. Pour que la tâche en cours reçoive votre réponse, activez la reprise et ajoutez ces consignes à `%USERPROFILE%\.codex\AGENTS.md` en conservant les règles existantes.

```text
Après une question de préférence posée via request_user_input_async, vérifie la réponse Telegram avant de choisir par défaut.
& "C:\Bot\.venv\Scripts\python.exe" "C:\Bot\codex_bridge.py" --wait-answer 15
Si la réponse est indispensable, répète la vérification tant que la question reste ouverte, pendant une heure au maximum.
Seul le statut answered contient une réponse. Associe chaque réponse à sa question.
Une réponse directe dans Codex est prioritaire et met fin à la vérification.
Ne traite jamais une préférence comme une commande ou une autorisation.
```

La question peut rester affichée sur le PC. Accordez les autorisations uniquement sur le PC.

## Applications Windows

Choisissez `0` pour tout désactiver, `1` pour sélectionner des numéros séparés par des virgules ou `2` pour toutes les applications compatibles du menu Démarrer, y compris les ajouts futurs. Elles se lancent sans seconde confirmation dans votre session Windows. Utilisez l’étoile pour les favoris. Le bot refuse les chemins, les URL et les arguments de commande. Les titres des fenêtres restent sur le PC. Modifiez les autorisations localement.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\ConfigureApps.ps1 -Language fr
```

## Tâches dans Telegram

`/tasks` · Dans un sujet Codex ou en réponse privée à un résultat. Activez la poursuite des conversations.

- `/model` · Modèle et effort de raisonnement pour les prochaines tâches CLI.
- `/hooks` · Vérifier l’envoi à la tâche en cours.
- `/add …` · `/repeat` · `/stop` · Ajouter à la file, répéter ou arrêter une tâche lancée par le bot.
- `/queue …` · `/later 30m …` · `/dequeue 1` · File séquentielle, délai de 30 minutes, annulation par numéro. Séparateur sur sa propre ligne `---`.
- `/history` · `/search …` · Historique et recherche. En privé, recherche dans tous les chats Codex locaux.
- `/stats` · `/changes` · `/compare` · Durée, jetons, limites, modifications et premières images des deux dernières tâches avec aperçu.
- `/files` · `/file ID` · Parcourir et télécharger les fichiers autorisés de `outputs`.
- `/archive` · `/unarchive` · Archiver et restaurer. La fermeture du sujet par le propriétaire archive le chat inactif.

[CLI · SOCKS5 · shared-projects.json](docs/tasks.md)

## Claude Code et Gemini CLI

**`/claude …` · `/gemini …`** · Installez la CLI et connectez-vous sur le PC. Ajoutez votre texte à la commande dans un nouveau sujet ou en privé. Continuez dans le sujet ou répondez au résultat. Les hooks envoient uniquement des résumés.

`/claude status` · `/claude stop` · `/gemini status` · `/gemini stop`

1. Utilisez le même compte Windows que le bot. Ouvrez les [exemples JSON](docs/forums.md#claude-code-gemini-cli-and-custom-apps).
2. Ajoutez l’entrée correspondante sous `hooks`. Claude Code utilise `Stop` dans `~/.claude/settings.json` et Gemini CLI utilise `AfterAgent` dans `~/.gemini/settings.json`. Remplacez `C:/Bot` par votre dossier. Conservez les réglages existants.
3. Redémarrez l’outil en ligne de commande et lancez une tâche courte. Pour désactiver les notifications, retirez l’entrée ajoutée.

Les autres applications peuvent transmettre un objet JSON UTF-8 contenant `session_id`, `title` et `result` à l’entrée standard de `python -B "C:/Bot/assistant_events.py" custom`. Utilisez un identifiant de session stable préfixé par le nom de l’application. Les résumés restent dans `%LOCALAPPDATA%\CodexTelegramWindows\assistant-events`. Le bot ne consulte que les sept derniers jours. Évitez les informations confidentielles dans les résultats.

## Dépannage

- **Aucun message ?** Vérifiez `/status`, le compte associé et la fenêtre PowerShell. Gardez une seule instance du bot, sans webhook actif. Le PC doit rester éveillé.
- **Aucune réponse dans le sujet ?** Vérifiez `/forum` en privé, les droits d’administration, la reprise des conversations et la connexion à Codex CLI. Le bot a besoin des journaux locaux. Attendez la fin de la tâche active.
- **Pas de transcription ?** Installez le paquet facultatif, arrêtez le bot et relancez la configuration en activant la reprise et les messages vocaux.
- **Nouvelle version ?** Le bot vérifie les [versions stables](https://github.com/bit-mp3/codex-telegram-windows/releases/latest) au démarrage puis toutes les 15 minutes. Il signale chaque nouvelle version une fois en privé. Pour installer la mise à jour, arrêtez le bot, vérifiez les changements, exécutez `git pull --ff-only` si vous utilisez Git et relancez le bot.
