# Contexte pour mes agents IA

Ce fichier est chargé au début de chaque session (Claude Code, opencode). Il est relié à `~/.claude/CLAUDE.md` par dotfiles (module brain). Garde-le court : avec la mémoire chaude, il doit tenir dans 4 000 caractères.

Remplace les passages entre crochets, supprime ce qui ne te sert pas.

## Qui je suis

- [Ton prénom, ton métier, ta langue de travail.]
- [Tes casquettes : par exemple pro (travail) et perso (projets personnels).]

## Où vit l'information

- [Outil de notes ou de documentation, s'il y en a un : ce qu'on y met.]
- [Forge git (GitHub, GitLab) : code, architecture, tâches.]
- **Ce dépôt** : ce que l'IA doit savoir de moi. Les faits durables sont dans `memoire/`, une fiche par projet dans `projets/`. Le détail des règles est dans `conventions.md`.

## Où lire dans ce dépôt (un seul saut)

| Besoin | Fichier |
|---|---|
| Un projet | `.compile/<casquette>/INDEX.md` (section Projets, générée), puis `projets/<nom>.md` |
| Un fait durable | `.compile/<casquette>/INDEX.md` (généré), puis le fait |
| Ranger, retrouver, faire le ménage | skills `ingest`, `query`, `lint` (autonomes) |
| Consigner une décision technique d'un projet | skill `adr` (dans le dépôt du projet, sur une branche à relire) |
| Format des fichiers | `conventions.md` (seulement pour écrire) |

Un projet git sans fiche est signalé au début de session : demander à l’utilisateur s’il veut une fiche et sous quel nom, puis la ranger avec `ingest`.

## Comment travailler

- Avant d'agir : regarder ce qui existe (ce dépôt, la documentation du projet, les tâches).
- Proposer avant tout changement de structure ; faire directement les mises à jour de contenu.
- Les règles d'un projet (son `CLAUDE.md`, son `README`) priment sur celles-ci.
- Pour retenir, ranger ou chercher dans ce dépôt, utiliser les skills `ingest`, `lint` et `query`.

## Jamais

- Écrire un secret (mot de passe, jeton, clé API) dans une note, un dépôt ou une conversation. Le nom d'un secret, oui ; sa valeur, jamais.
- Supprimer quoi que ce soit sans mon accord explicite.
