# ADR 0015 — Preuve de pull request à la mise à jour

- Statut : accepté
- Date : 2026-12-20
- Complète : la vérification des signatures de `dotfiles update` ([Sécurité](../securite.md#signature-des-commits-à-la-mise-à-jour))
- Liée à : issue #189

## Contexte

`dotfiles update` exécute sur chaque Mac le code poussé sur `main`. Il accepte deux sortes de commits : ceux signés par une clé SSH de ce Mac, et ceux signés par la clé de GitHub (web-flow), en partant de l'idée que ce sont des fusions de pull request. Or GitHub signe aussi avec cette clé une modification faite dans l'interface web **directement sur `main`**, et des commits créés par l'API (Actions, apps). Quiconque a le droit d'écrire dans le dépôt, ou un jeton volé, un agent manipulé, peut donc pousser du code signé « GitHub » sans pull request.

## Décision

1. **Pour chaque commit signé par la clé de GitHub**, `trust_check` demande à l'API de GitHub les pull requests qui le portent (`GET /repos/{dépôt}/commits/{sha}/pulls`). Le commit n'est accepté que si l'une d'elles est **fusionnée** (`merged_at`) **dans la branche suivie** (`base.ref` = `main`). Cela couvre les fusions écrasées (le cas de ce dépôt), les commits de fusion et les fusions par rebase.
2. **Pas de réponse, pas de mise à jour** : API muette, réseau coupé, limite atteinte ou dépôt hors de `github.com`, le commit est refusé avec la raison. `--no-verify` reste possible, après relecture.
3. **Le jeton du dossier** (celui que git utilise pour le fetch, lu par `git credential fill`) sert pour un dépôt privé. Il passe par l'entrée standard de `curl`, jamais en argument.
4. Le dépôt vient de l'adresse d'`origin` (`DOTFILES_UPDATE_REPO` le fixe, pour les tests).

## Conséquences

- Une modification faite directement sur `main` dans l'interface web n'atteint plus les Macs : il faut une pull request.
- Une mise à jour demande un appel à l'API par commit signé par GitHub, en plus du `git fetch` : quelques dizaines de millisecondes chacun.
- Reste hors de portée : un compte qui ouvre et fusionne lui-même sa pull request. La protection de branche (relecture obligatoire) ou la CI (#53, avec `permissions: contents: read`) la complèteraient.
