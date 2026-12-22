# ADR 0009 — Portée des skills : global, casquette, projet

- Statut : accepté
- Date : 2026-12-14
- Complète : [ADR 0003](0003-modules-brain-cockpit.md) (module brain), [ADR 0004](0004-casquettes-et-acces.md) (casquettes) et [ADR 0006](0006-brain-local-puis-distant.md) § 3 (skills uniques)
- À accorder avec : l'ADR du second cerveau (#115) et le format des fiches du vault (#111)

## Contexte

- Aujourd'hui, `~/.claude/skills` est un lien vers `skills/` du dépôt de contexte : toutes les skills sont globales, quelle que soit la casquette. Une skill pro est visible dans une session perso, et inversement.
- Un `npx skills add -g` écrit à travers ce lien, donc directement dans le dépôt git.
- Un projet peut avoir ses propres skills versionnées (`<repo>/.claude/skills`). Elles ne doivent jamais être écrasées ni polluer `git status`.
- Claude Code et opencode ne découvrent pas les skills de la même façon (spike #122).

## Résultat du spike #122

| | Claude Code | opencode |
|---|---|---|
| Skill ajoutée après le démarrage | prise en compte (dossiers surveillés) | liste recalculée à chaque étape (non testé) |
| `~/workspace/<compte>/.claude/skills` lu depuis un dépôt en dessous | non : remonte seulement jusqu'à la racine du dépôt git (sauf `--add-dir`) | oui (testé) : remonte jusqu'à la racine du système de fichiers |
| Dossiers lus | `.claude/skills` | `.opencode/skills`, `.claude/skills`, `.agents/skills` |

Sources : [documentation Claude Code](https://code.claude.com/docs/en/skills), [documentation opencode](https://opencode.ai/docs/skills/) et un test réel sur opencode. Le comportement de Claude Code n'a pas été testé sur machine ; c'est à revérifier si une version change la découverte.

## Décision

### 1. Trois portées, une source

La source de toutes les skills est le dépôt de contexte, rangée par portée :

| Portée | Dossier source | Visible dans |
|---|---|---|
| Commun | `skills/commun/<nom>/` | toutes les sessions |
| Casquette | `skills/<casquette>/<nom>/` | les dossiers de cette casquette |
| Projet | dossier du projet, `skills/<nom>/` (`projets/<projet>/skills/<nom>/`, chemin final selon #111 et #115) | les sessions de ce projet |

Les skills archivées vont dans `archives/skills/<portée>/`. Une skill n'existe qu'à un endroit ; la déplacer de portée est un déplacement, pas une copie.

### 2. Les liens sont une vue calculée

`dotfiles brain skills apply` calcule les skills effectives d'un dossier et pose des liens ; il n'écrit jamais dans la source.

- **Global** : `~/.claude/skills` devient un vrai dossier (liens vers `skills/commun/` plus les skills non gérées conservées). Un `npx -g` n'écrit plus dans git.
- **Casquette et projet** : selon le spike, pour Claude Code, des liens posés dans le dépôt par `apply` au début de session ou à `brain sync` ; pour opencode, les skills de la casquette peuvent vivre dans `.claude/skills` du dossier du compte, qu'il lit en remontant.
- **Priorité** : projet, puis casquette, puis commun. Un nom déjà pris par une skill non gérée est ignoré et signalé.

### 3. Additivité : on ne touche jamais à ce qui n'est pas à nous

- Un manifeste par machine (`~/.local/state/dotfiles/`) liste les liens posés. Seules ses entrées sont créées, mises à jour ou nettoyées.
- Les liens posés dans un dépôt sont exclus **un par un** dans `.git/info/exclude`, jamais le dossier entier : les skills versionnées du projet restent suivies.
- Un lien qui recouvrirait un chemin versionné (`git ls-files`, par exemple après un `git pull`) est retiré, jamais écrasé.
- Si `.claude/skills` d'un projet est lui-même un lien, rien n'est posé.
- Un worktree est traité comme un dépôt à part.

### 4. Importer des skills existantes : jamais automatique

`dotfiles brain skills adopt` détecte les skills non gérées (`~/.claude/skills`, `.claude/skills`, `.agents/skills`, `.opencode/skills`) et propose, pour chacune, de la copier dans le dépôt de contexte avec la portée choisie, ou de la laisser.

- Jamais de déplacement, jamais de lien inversé.
- Passage par le module d'écriture commun (transaction, contrôles de secrets et d'injection).
- Relecture obligatoire quand la skill contient des scripts : une skill est du code exécuté par un agent (voir `docs/securite.md`).
- Les skills récupérées par `npx` restent non gérées tant qu'elles ne sont pas adoptées explicitement.

### 5. Écrire la source : CLI et cockpit

La CLI (`skills add`, `move`, `archive`, `rm`, `list`) et le cockpit passent par le même module d'écriture. Le cockpit n'écrit que la source ; les liens sont posés par `apply`. Suppression : confirmation explicite ; l'archivage est la voie par défaut.

### 6. Provenance, écart et détachement (amendement du 17/12/2026, #174)

Une skill adoptée depuis un projet (§ 4) existe en deux exemplaires : l'original, versionné par le projet, et la copie du dépôt de contexte. Le principe « une skill n'existe qu'à un endroit » n'y tient plus ; l'amendement garde la copie, mais la relie à sa source.

- **La source de vérité est le projet.** La copie est un miroir. dotfiles n'écrit jamais dans le dépôt versionné d'un projet.
- **Provenance** : à l'adoption, `metadata` du `SKILL.md` copié reçoit `origine: projet` (déjà là), `source: projet:<nom>`, `source-chemin` (chemin dans le projet) et `source-empreinte` (empreinte du dossier au moment de la copie ou de la dernière mise à jour). L'empreinte sert de base commune.
- **Écart à trois états**, calculé quand le projet est présent sur la machine (dotfiles retient l'emplacement des projets vus) : *identique* ; *projet modifié* (l'original diffère de l'empreinte, pas la copie) ; *copie modifiée* ; *conflit* (les deux) ; *original introuvable* (projet absent ici : ni erreur ni blocage). Il est affiché par `skills lint`, `skills list --ici`, au début de session et dans le cockpit.
- **Mise à jour proposée, jamais automatique** : `skills sync <nom>` recopie le projet vers la copie, par la branche de revue, avec les mêmes contrôles qu'une adoption (`--relu` si du code a changé) ; dans un conflit, il montre la différence et ne choisit pas.
- **Réutiliser ailleurs** : une skill adoptée n'existe qu'une fois dans le dépôt de contexte. Pour la rendre disponible dans une casquette ou en commun, `skills move` la déplace de portée ; `source` et l'empreinte suivent, donc l'écart continue d'être calculé. En quittant la portée `projet:<nom>`, la copie perd `origine: projet` : elle devient archivable et le curateur la juge sur l'usage de sa nouvelle portée. Seule une copie restée dans la portée du projet n'est jamais archivée ; l'exemplaire versionné par le projet, lui, n'est pas géré par dotfiles.
- **L'exemplaire du projet reste** et continue de masquer la version gérée dans ce projet ; `skills lint` le signale s'il diverge. Le retirer du projet est l'affaire du projet.
- **Quitter le projet** : `skills detach <nom>` fait de la copie la source. Le suivi par empreinte et `origine: projet` disparaissent, `source` reste en historique (`ancienne-source`), et le curateur la juge comme une skill ordinaire.
- **Mise en œuvre** : `skills sync`, comme `skills adopt` et `skills move`, est un geste de l'utilisateur : un commit direct, poussé, après les mêmes contrôles (la branche de revue est la voie du curateur et de la revue de session). En conflit ou sans empreinte (`skills sync --relier` relie les copies adoptées avant l'amendement), `--ecraser` prend explicitement la version du projet ; le cockpit ne met à jour qu'une copie seule en retard et renvoie à la CLI dans les autres cas. `skills restore` remet une skill archivée en service.
- **Écartées** : mise à jour automatique de la copie (une modification du projet entrerait dans les skills de toutes les sessions sans relecture) ; écriture dans le projet (hors du périmètre de dotfiles) ; une copie par portée (désynchronisation multipliée).

## Conséquences

- Plus de fuite de skills entre casquettes ; un `npx -g` n'abîme plus le dépôt de contexte.
- Une migration est nécessaire (`dotfiles brain skills migrate`, avec accord, ancien contenu gardé dans `.avant-brain/`), ainsi que l'adaptation de `skills/*/SKILL.md` (cockpit, curateur, revue, lint) à la nouvelle arborescence (#123).
- Le lint et le curateur apprennent les portées : doublon de nom entre portées, casquette inconnue, lien cassé, skill non gérée qui en masque une gérée (#129).
- `apply` s'exécute à chaque début de session : il doit être rapide et idempotent.
- Découpage : #123 (dossiers et migration), #124 (`apply`), #125 (tests), #126 (CLI), #127 (`adopt`), #128 (cockpit), #129 (lint et curateur), #130 (doc).
