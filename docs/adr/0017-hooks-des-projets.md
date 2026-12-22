# ADR 0017 — Les hooks des projets (husky) à côté de ceux de dotfiles

- Statut : accepté
- Date : 2026-12-21
- Liée à : #248 (gitleaks masqué par un `core.hooksPath` local), recette de `docs/depannage.md`

## Contexte

dotfiles pose ses hooks par un `core.hooksPath` global (gitleaks au commit, puis les hooks de `.git/hooks`). husky active ceux d'un projet en écrivant un `core.hooksPath` local, ce qui masque ceux de dotfiles. Il le fait au `npm install` : un projet conteneurisé, où l'installation se fait dans le conteneur, n'a jamais ses hooks actifs sur le Mac, sans que rien ne le dise. Les activer demandait node, husky, et la recette `~/.config/husky/init.sh` copiée à la main.

## Décision

1. **Rien dans ce que le projet versionne.** Tout passe par `.git/` (config, `info/exclude`), `~/.config/`, et un `mise.local.toml` exclu par `.git/info/exclude`, jamais par le `.gitignore` du projet.
2. **Le relais est géré par dotfiles** : `~/.config/husky/init.sh`, que husky 9 charge avant chaque hook d'un projet. Il lance le hook de dotfiles du même nom (gitleaks au commit), sans la chaîne vers `.git/hooks` : le projet garde ses propres hooks, rien ne tourne deux fois. L'entrée des hooks qui en lisent une (`pre-push`, `post-rewrite`) est gardée et rendue au hook du projet. Un refus du hook de dotfiles arrête le hook, comme sans husky.
3. **`dotfiles hooks activer [dossier]`** active husky 9 dans un dépôt : le husky du projet s'il est installé (`node_modules/.bin`), sinon husky pour ce projet seulement (`mise.local.toml` : `npm:husky`, et node s'il manque). `--retirer` défait ce qu'il a posé. Il prévient quand les hooks lancent des outils du projet (`npx`, `npm`, `yarn`, `pnpm`, `bun`) absents du Mac (projet conteneurisé).
4. **`doctor`** ne signale plus un dépôt husky 9 dont le relais est en place ; il signale un dépôt qui a des hooks husky inactifs. `dotfiles clone` le dit aussi.
5. husky 8 (`~/.huskyrc`, déprécié) n'est pas géré : `hooks activer` le refuse et `doctor` continue de signaler gitleaks masqué.

## Conséquences

- Une limite de husky reste : il ne lance rien, pas même le relais, pour un hook que le projet n'a pas. Un projet husky sans `.husky/pre-commit` n'a pas gitleaks au commit ; `doctor` le signale.
- Un `~/.config/husky/init.sh` écrit à la main (ancienne recette) est remplacé par celui de dotfiles.
- `XDG_CONFIG_HOME` réglé ailleurs que `~/.config` : husky y cherche le relais, que `hooks activer` y lie. Le relais, lui, vise toujours `~/.config/git/hooks`, le `core.hooksPath` de `~/.gitconfig` (#328).
