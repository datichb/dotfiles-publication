# ADR 0003 — Des modules indépendants : socle, brain et cockpit

- Statut : accepté
- Date : 2026-12-10
- Issues : #61, #63, #65, #66, #67, #68
- Complète : [ADR 0002](0002-config-agents-ia.md) (section 3 et alternative « second dépôt privé », voir § 7)

## Contexte

`dotfiles` configure un Mac : comptes, jetons, outils, langages, outils IA. On veut y ajouter une seconde famille de fonctions, appelée ici **brain** : un contexte, une mémoire et des skills partagés par les agents IA (Claude Code, opencode), identiques sur plusieurs machines et lisibles depuis un téléphone.

- Les agents lisent des fichiers locaux au démarrage (`CLAUDE.md`, `AGENTS.md`, `skills/`). Chaque machine a aujourd'hui sa propre copie ; la mémoire automatique de Claude Code est même propre à chaque machine et à chaque projet.
- L'export de l'ADR 0002 transporte la config Claude Code d'un Mac à un Mac neuf. C'est une photo, pas une synchronisation : il ne garde pas deux ou trois Mac à jour au quotidien.
- Le contenu (qui je suis, ma mémoire, mes skills) est personnel. La règle du dépôt reste : rien de personnel ni de secret n'y est versionné.
- Tout le monde n'en veut pas : `dotfiles` doit rester complet sans cette partie.
- À terme, on veut une interface pour gérer ce contenu (le **cockpit**), et voir l'état de chaque Mac.

Inspirations étudiées : la méthode CAPE (Contexte, Accès, Production, Entretien) de Thom Richard, la boucle d'apprentissage de Hermes Agent (Nous Research), le motif « LLM Wiki » d'Andrej Karpathy, les standards ouverts Agent Skills et `AGENTS.md`, et les outils de synchronisation de la config Claude Code par git. Le format du contenu et la boucle d'apprentissage sont décrits dans l'ADR 0001 du dépôt de contexte (voir § 2) ; celle-ci ne décrit que l'outillage.

## Décision

### 1. Trois modules, une règle de dépendance

| Module | Rôle | Activation |
|---|---|---|
| **socle** | La config du Mac (existant), barre des menus comprise | toujours |
| **brain** | Branche un dépôt de contexte sur les agents, le synchronise, lance la revue, le lint et le curateur | `dotfiles module add brain`, ou une question d'`install.sh` ; désactivé par défaut |
| **cockpit** | Interface de gestion du contenu partagé | `dotfiles module add cockpit` ; demande brain |

- Le socle ne dépend d'aucun module. Sans brain : aucun hook, aucun lien, aucune commande `brain`, et la barre des menus n'affiche rien du brain.
- Brain utilise du socle les comptes, le trousseau et le générateur, par des commandes documentées (`secret`, `dotfiles-secret-exec`, `dotfiles regen`), jamais en lisant leurs fichiers internes.
- Le cockpit ne parle qu'au dépôt de contexte (git) et aux commandes `dotfiles brain … --json`.
- `tests/run.sh` couvre le socle seul, puis le socle avec brain : le premier parcours doit passer sans aucune trace du second.

### 2. Le contenu vit dans un dépôt séparé, propre à chaque utilisateur

Le contenu (contexte, mémoire, skills, déclaration des connecteurs, casquettes) vit dans un **dépôt git privé, à chaque utilisateur le sien**. Ce dépôt-ci ne contient que l'outillage et un modèle de départ vide.

- Le contrat entre les deux est minimal : le chemin du clone (`brain.repo` dans la config locale), les liens posés dans `~/.claude/` et la config d'opencode, les hooks des agents, et `dotfiles brain status --json`.
- Le dépôt de contexte reste utilisable **sans dotfiles** : son README explique comment poser les liens et les hooks à la main, sur macOS comme sous Linux.

### 3. Langages : bash là où la vitesse compte, Python pour le reste

- **Restent en bash** (le bash 3.2 de macOS) : `install.sh`, ce que zsh charge à l'ouverture du terminal, les assistants appelés à chaque commande (identifiants git, Docker, lanceur des serveurs MCP). Un passage en Python se mesure d'abord (temps de démarrage).
- **Python** (bibliothèque standard seulement, version épinglée par mise) pour les nouveaux modules : brain et le serveur du cockpit. Ils lisent des en-têtes YAML, produisent du JSON et doivent tourner aussi sous Linux.
- Le socle bash migre au cas par cas, quand on doit de toute façon y toucher ; le générateur (`dotfiles-generate`) est le premier candidat.
- L'interface du cockpit est écrite en TypeScript.

### 4. Des sorties JSON, dont le cockpit et la barre des menus sont des clients

- `dotfiles status --json` (existant) et `dotfiles brain status --json` (nouveau) sont l'interface stable.
- Aucune interface ne recalcule l'état elle-même : elle lit ces sorties.

### 5. Le cockpit gère le partagé, la barre des menus gère la machine

**Cockpit** : tout ce qui est commun aux machines. Consulter la mémoire, valider ou refuser les propositions de la revue, écrire ou corriger un fait ou une skill à la main, gérer la fraîcheur des skills (épingler, archiver), gérer les connecteurs déclarés et les casquettes.

- Local d'abord : `dotfiles cockpit` sert l'interface sur `localhost`.
- Préparé pour passer en ligne ou en auto-hébergement sans réécriture : serveur et interface séparés par une API, accès au contenu **uniquement par git** (son propre clone), authentification prévue dès le départ (désactivée sur `localhost`).
- Il n'a accès ni à l'état ni au trousseau d'un Mac.
- Écritures : une action de l'utilisateur est un commit direct ; une proposition de l'IA passe par une pull request (ADR 0001 du dépôt de contexte).

**Barre des menus** : l'état du Mac où elle tourne. Le plugin SwiftBar existant gagne, si brain est actif : retard de synchronisation et conflits du dépôt de contexte, propositions en attente, trousseaux par casquette (verrouillés ou non), secrets manquants. Les actions locales y sont permises, puisqu'elles s'exécutent sur la machine même : déverrouiller, `dotfiles update`, ouvrir le cockpit. Une appli native ne sera écrite que si SwiftBar devient limitant.

### 6. La revue tourne sur un modèle choisi localement

La revue (ADR 0001 du dépôt de contexte) est lancée **à la demande** : `dotfiles brain review`, ou `/retenir` dans une session opencode. Elle n'est plus déclenchée par les hooks de fin de session et d'avant compaction, trop coûteux en appels de modèle tant que la revue n'a pas fait ses preuves (décision du 2026-12-12 ; `brain init` retire les anciens hooks). L'outil et le modèle se règlent par machine, rien n'est versionné :

```bash
dotfiles set brain runner claude-code      # ou opencode
dotfiles set brain account litellm         # un compte dotfiles existant, clé au trousseau
dotfiles set brain model <modele-leger>
```

- La clé reste hors de portée de l'agent, avec les mêmes garde-fous que pour Claude Code et opencode (ADR 0002, #45).
- L'agent de revue ne peut écrire que dans le clone du dépôt de contexte, sur sa branche de revue.
- Mise en œuvre (#65) : les trois réglages sont `brain_runner`, `brain_review_account` et `brain_model` de la config locale. L'agent travaille dans une copie de travail à part (`git worktree`), avec les seuls outils de lecture et d'écriture ; dotfiles contrôle ensuite le diff (chemins permis, secrets, injections, Unicode invisible) avant de commiter, ce qui vaut pour tout outil, y compris `opencode`.
- Vérifié dans les docs : Claude Code passe `transcript_path` aux hooks `SessionEnd` (budget de 1,5 s, relevé jusqu'à 60 s par le délai du hook) et `PreCompact` ; une passerelle compatible OpenAI (chat completions), donc utilisable par le runner `opencode` via un compte LiteLLM, pas par Claude Code. Non vérifié : les drapeaux de `opencode run`.

### 6 bis. Le plugin opencode

opencode v2 n'a pas de hooks de fichier comme Claude Code : l'intégration passe par un plugin serveur, `~/.config/opencode/plugins/dotfiles-brain.js`, un fichier unique généré par `dotfiles brain init` (pas de paquet npm). Vérifié dans la documentation d'opencode 2.5 : `ctx.event.subscribe`, `ctx.session.instructions.entry.put`, `ctx.command.transform`, `ctx.session.get`, et l'export `opencode session export <id>` (JSON : `info`, `messages`).

- **Début de session** (`session.created`, sauf sessions de sous-agents) : le plugin lance `dotfiles brain hook session-start` depuis le dossier de la session, pour obtenir la bonne casquette, et injecte la sortie (mémoire chaude, notes) comme entrée d'instructions `brain-memoire`. Après une compaction (`session.compaction.ended`), il la ré-injecte sans nouveau pull.
- **Synchronisation** : un verrou de fichier (`sync.lock`) évite que des sessions simultanées lancent plusieurs `git pull` (ce qui abîme `FETCH_HEAD` : « Cannot fast-forward to multiple branches »), le plugin passe `--min-interval 60`, et `sync` retombe sur `fetch` puis `merge --ff-only` si `pull` échoue.
- **Usage des skills** : `session.skill.activated` appelle `brain hook skill-used`, comme le hook `PostToolUse(Skill)` de Claude Code.
- **Revue** : commande `/retenir`, qui lance `dotfiles brain review --opencode-session <id>` ; `transcript_text` lit l'export d'opencode (messages `user` et blocs `text` des messages `assistant`, sans raisonnement ni sorties d'outils).
- **Observabilité** : le plugin écrit `~/.local/state/dotfiles/opencode-plugin.json` (chargement, dernier événement, charge utile brute de chaque type d'événement) ; `brain status` l'affiche. La documentation ne détaille pas les champs des événements : le plugin les lit de façon défensive (`sessionID`, `directory`, `parentID`, `name`, avec repli sur `ctx.session.get`).
- **Mises à jour** : ce que le module pose hors du dépôt (liens, hooks, plugin) et l'interface du cockpit suivent la version de dotfiles sans qu'on refasse `brain init` ni `module add cockpit` : `dotfiles update` appelle `dotfiles module refresh` après avoir appliqué, y compris quand il n'y a rien de nouveau. Le plugin est comparé octet pour octet à la version livrée ; l'interface du cockpit, à l'empreinte de `cockpit/ui`.
- **Limites** : depuis l'[ADR 0007](0007-comptes-ia-par-casquette.md), `opencode` démarre en `--standalone` (serveur privé par session) : le plugin est chargé à chaque lancement, sans service à relancer. L'extension d'éditeur et l'appli de bureau, qui s'attachent au service partagé, ne le chargent pas. Les sorties de hook de Claude Code et d'opencode restent le même contrat texte.

### 7. Ce qui change pour l'ADR 0002

- **Sans brain** : rien. L'export transporte `CLAUDE.md`, `skills/`, `agents/`… comme aujourd'hui.
- **Avec brain** : ces fichiers sont des liens vers le dépôt de contexte. L'export ne les copie plus ; il garde la config du module (chemin, outil et modèle de revue), sans aucun jeton.
- L'alternative « un second dépôt privé pour la config Claude », écartée par l'ADR 0002 parce que l'export suffisait, est retenue ici pour un autre besoin : la synchronisation quotidienne entre plusieurs machines, que l'export ne couvre pas.

### 8. La mémoire automatique de Claude Code est observée avant toute décision

Elle reste active trois à quatre semaines. La revue la lit sans la modifier ni la vider, et `dotfiles brain status` compare ce qu'elle a noté à ce que la revue propose (doublons, faits utiles, bruit), machine par machine. On décide ensuite : la désactiver, la récupérer puis la vider, ou garder les deux.

## Conséquences

- Un utilisateur de `dotfiles` sans brain ne voit aucun changement.
- Deux langages à maintenir ; la frontière est fixée par la vitesse, pas par le confort.
- Le cockpit et la barre des menus ne dupliquent aucune logique : un bug d'état se corrige à un seul endroit.
- Le cockpit en local n'est pas accessible depuis un téléphone. Sur mobile, on passe par GitHub (pull requests, inbox) et par les connecteurs de l'appli Claude.
- La revue coûte un appel de modèle par session ; d'où un modèle léger, choisi par machine.
- Le nom `dotfiles` décrira mal le produit quand le cockpit existera : on le renommera à ce moment-là.

## Alternatives écartées

- **Tout réécrire en Python** : plus simple à entretenir, mais plus lent pour ce que zsh charge et ce que git appelle à chaque commande ; et `install.sh` doit tourner avant que Python soit installé.
- **Deux dépôts de code** (dotfiles et brain) : il faudrait dupliquer le trousseau, les comptes et les garde-fous, ou publier une bibliothèque commune. L'indépendance est tenue par la règle de dépendance et les tests, pas par le nombre de dépôts.
- **Le contenu dans ce dépôt** : contraire à la règle « rien de personnel ».
- **Notion comme stockage** : les agents ne le lisent pas au démarrage, pas d'historique ni de relecture des changements, et le plan gratuit est limité à 5 000 blocs.
- **Une base de mémoire dédiée (Mem0, Zep, Letta…)** : pensées pour des milliers d'utilisateurs, opaques, et une base à héberger pour quelques centaines de faits.
- **Un cockpit qui gère aussi l'état des Mac** : il devrait atteindre le trousseau et agir à distance ; la barre des menus le fait sur place, sans ouvrir de porte.
- **Des rappels en cours de session** (comme Hermes) : ils coûtent des tokens et invalident le cache du prompt ; la revue en fin de session suffit.
