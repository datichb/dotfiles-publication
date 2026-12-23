# Contribuer

[← README](../README.md)

1. Crée une branche, fais ton changement, puis lance les tests :
   ```bash
   tests/run.sh      # Linux ou macOS, faux trousseau et faux chezmoi : ne touche pas à ta config
   ```
   Environ 5 minutes. Options : `PART=brain tests/run.sh` (une seule partie), `SERIAL=1` (l'une après l'autre, sortie en direct), `TIMING=1` (durée de chaque parcours), `TIMING=2` (et de chaque vérification ; à lancer avec `PART=` : en parallèle, les parties se partagent le processeur et les durées gonflent), `TRACE_FAIL=1` (rejoue chaque condition en échec avec la trace de ses commandes), `KEEP=1` (garde le dossier de test), `CI=1` (une partie sautée, faute de zsh, de navigateur ou de vrai `ssh-keygen`, compte comme un échec). Avant la PR, lance aussi `tests/shellcheck.sh` (avertissements sur le code livré). Il faut Python 3.11 ou plus (`tomllib`) : `mise install python@3.13` si ton système est plus ancien.
2. Ouvre une pull request. Un mainteneur la relit avant de fusionner. La CI ne tourne pas à chaque PR (les minutes du compte sont comptées) : pose l'étiquette **`ci`** pour la lancer, elle repart alors à chaque push tant que l'étiquette reste (voir [CI](#ci)). **Fusionne en « squash »** : GitHub signe alors le commit unique, et `dotfiles update` l'accepte. Une fusion classique ramène sur `main` les commits de ta branche, et `update` refuse ceux qui ne sont pas signés ([Sécurité](securite.md#signature-des-commits-à-la-mise-à-jour)).

## Règles

- **Aucun secret ni rien de personnel** dans le dépôt : ça va dans `chezmoi.toml` ou dans le trousseau. Dans les exemples et les tests, utilise des domaines réservés (`*.example`, `example.com`) plutôt que des noms réels.
- Les scripts doivent tourner avec le **bash 3.2** de macOS : pas de tableaux associatifs ni de `${x,,}`. Le Python des commandes (`dotfiles-brain`, `contexte.py`, cockpit) tourne avec le **Python 3.9** d'Apple : pas de `match`, pas d'f-string imbriquée avec les mêmes guillemets (PEP 701) ; `tests/py-compat.py` le vérifie. Les tests, eux, demandent Python 3.11.
- **Un bug corrigé = un test** dans la partie qui convient (`tests/parties/<partie>.sh`), qui échoue sans la correction.
- **Sorties** : un conseil s'écrit « … → commande » dans `ok`, `warn` ou `empty` (la commande s'affiche en gras, c'est elle qu'on copie) ; un tableau passe par `table` (lignes TSV, la première est l'en-tête), qui compte les caractères et non les octets : pas de `printf '%-Ns'` sur du texte accentué. Une commande nouvelle apparaît dans `usage` : l'aide ciblée (`dotfiles help <commande>`) et la suggestion en cas de faute s'en servent.
- **Questions** : `ask` (texte), `ask_yn` (oui/non, redemande sur une réponse inconnue), `choose` (liste : numéro, nom, ou fzf) ; un argument manquant se demande seulement si `interactive` (un terminal), sinon `die` avec l'usage, pour les scripts.
- **Une décision de structure = une ADR** dans `docs/adr/` (numéro suivant, Contexte, Décision, Conséquences), écrite avant le code ; une recherche qui la prépare va dans `docs/recherche/`, avec ses sources.
- **Un changement que l'utilisateur voit = une ligne dans `NOUVEAUTES.md`**, sous la date du jour, écrite pour lui : `dotfiles update` et la barre des menus l'affichent à la place des commits. Rien pour une correction interne ou un test.
- **Une commande ajoutée ou changée = sa ligne dans `docs/commandes.md`** (une phrase) ; les explications vont dans le guide du sujet (`outils-ia.md`, `brain.md`, `cockpit.md`) et, s'il s'agit d'une fonctionnalité, une courte section dans le README. Chaque page garde son sommaire « Dans cette page » à jour.

## CI

Deux workflows, en lecture seule sur le dépôt (`permissions: contents: read`, actions épinglées par commit) : `ci.yml` sous Linux (`tests/shellcheck.sh`, types du cockpit avec `tsc --noEmit`, `CI=1 tests/run.sh` avec zsh, un vrai Chromium et un vrai `ssh-keygen`) et `ci-macos.yml` (les mêmes tests sous `/bin/bash` 3.2 et les outils BSD). macOS est à part parce que ses machines se font parfois attendre longtemps : la release ne suit que la CI Linux, le résultat macOS s'affiche à côté.

| Quand | Linux | macOS |
|---|---|---|
| PR avec l'étiquette `ci` (à la pose, puis à chaque push) | oui | non |
| Version (tag `v*`) | oui | oui |
| Bouton « Run workflow » (onglet Actions) | oui (CI) | oui (CI macOS) |
| Dépôt public : chaque push sur `main` | oui ; verte, elle déclenche la release (`version.yml`) | oui |
| Dépôt public : chaque PR | oui | non |

Une autre étiquette posée sur une PR ne relance rien ; un nouveau push annule l'exécution en cours de la même PR. Si un parcours navigateur échoue en CI, relance-le en local avec `DOTFILES_COCKPIT_TRACE=/tmp/trace.tsv PART=interface tests/run.sh` : la trace donne la durée de chaque appel au cockpit.

## Publier une version

Le dépôt public [`datichb/dotfiles-publication`](https://github.com/datichb/dotfiles-publication) reçoit un instantané par version ([ADR 0019](adr/0019-publication.md)) : l'état de `origin/main`, sans `docs/recherche/` ni `publication/`, en un seul commit, numéro `vAAAA.MM.JJ` dans `VERSION`. Quand la CI est verte sur ce commit, `.github/workflows/version.yml` crée l'étiquette et la release (notes : la dernière rubrique de `NOUVEAUTES.md`) : une version publiée est toujours une version testée, et il n'y a rien à cliquer. Le même workflow écrit ensuite la formule Homebrew de cette version dans le tap ([ADR 0020](adr/0020-livraison-homebrew.md), `.github/scripts/formule-tap.sh`), avec le secret `TAP_TOKEN` du dépôt public : un jeton fine-grained limité à `homebrew-tap`, droit Contents en écriture. Sans ce secret, rien ne part vers le tap.

```bash
git clone https://github.com/datichb/dotfiles-publication ~/workspace/github-perso/dotfiles-publication   # une fois
publication/publier.sh --essai ~/workspace/github-perso/dotfiles-publication   # prépare sans envoyer : relis avec git show --stat
publication/publier.sh ~/workspace/github-perso/dotfiles-publication           # publie
```

La doc en ligne (<https://dotfiles.datiche.fr/>) est le site GitHub Pages du dépôt public : le README, `NOUVEAUTES.md` et `docs/`, rendus depuis la racine de `main` (`_config.yml` exclut le code), sur le domaine du fichier `CNAME` (chez OVH : un CNAME de `dotfiles` vers `datichb.github.io`). Il se reconstruit à chaque publication ; à activer une fois dans Settings → Pages (Deploy from a branch, `main`, `/ (root)`).

Rien de personnel ni d'interne ne part : ni nom, ni machine, ni service de ton installation ou de ton travail. Dans la doc, le code et les tests, les exemples restent génériques (`*.example`, Alice, Camille). `publication/publier.sh` refuse de publier un instantané qui contient un des motifs de `publication/interdits` (liste qui reste dans l'atelier : complète-la au besoin).

Une version passe par ce script, envoyé depuis ton Mac, avec l'identité de ton compte (celle du dossier où est rangé le clone public).

Le script refuse aussi s'il n'y a rien de nouveau, si le clone public a des changements, ou s'il reste un lien vers les recherches. La CI du dépôt public tourne alors sous Linux et macOS (minutes gratuites pour un dépôt public).

## Écrire un test

Stratégie ([ADR 0008](adr/0008-strategie-de-tests.md)) : des tests **pertinents** et **rapides**, **fonctionnels au maximum** ; un test unitaire seulement quand un parcours ne peut pas vérifier la règle.

Les tests décrivent des **parcours** (ce que fait l'utilisateur) et, dans chacun, des **comportements** observables :

```bash
journey "J'installe et je retire des outils"
check "app remove désinstalle et ne retire que les dépendances devenues orphelines" \
  '! brew list --versions ffmpeg' \
  '! brew list --versions x264 && brew list --versions lame'
```

- **Une option d'un outil tiers qui demande une version récente** : ajoute une ligne à `DOTFILES_MIN_VERSIONS` (`common.sh`) avec la raison, sourcée par les notes de version de l'outil ; `doctor` la vérifie.
- **Doc et aide vont ensemble** : une commande ajoutée à l'aide a sa ligne dans `commandes.md`, et l'inverse ; un test le vérifie (`tests/doc-aide.py`), ainsi que les chiffres promis par `brain.md` (budgets, délais du curateur), lus dans `contexte.py`.
- **L'aide est la source de la complétion** : une commande, une sous-commande ou une option ajoutée à l'aide (`usage` de `dotfiles` ou de `secret`) se complète sans rien d'autre. Un nouveau paramètre (`<nom>`, `<compte>`…) se relie à ses valeurs dans `complete_values`.
- Un `check` = un comportement, avec autant de conditions que nécessaire ; en cas d'échec, la condition fautive est affichée.
- Vérifie l'**état** (config, paquets, fichiers générés, JSON de `status --json`) plutôt que le texte affiché. Le texte se teste dans les parcours de rendu : « Le terminal parle une seule langue » (dates, pluriels, aide, colonnes, conseils), le rendu de `status` et le parcours du cockpit dans un vrai navigateur. Une règle d'affichage se vérifie sur une vraie sortie, pas en appelant la fonction (`pl`, `when_date`, `_hint`).
- Inutile de vérifier que la config TOML reste valide ou qu'aucun jeton n'est écrit sur disque : ces **invariants** sont contrôlés automatiquement à la fin de chaque parcours.
- `status` coûte quelques appels à Homebrew : calcule-le une fois par étape (`st`, puis `js '.chemin'`).
- Un test de régression le dit dans son nom : « … (régression) ».
- **Sept parties indépendantes** (`config`, `packages`, `update`, `brain`, `casquettes`, `cockpit`, `interface`), lancées en parallèle : chacune a son propre Mac de test, construit par un court prélude (comptes, outils). Mets ton parcours dans la partie dont il dépend, et fais-le démarrer d'un état que cette partie construit elle-même.
- Ce qu'on voit et fait dans l'interface du cockpit se teste dans `tests/ui/parcours.mjs` (partie `interface`, vrai navigateur). Ils finissent par un passage axe-core (accessibilité, chaque écran, clair et sombre). Une fois : `npm --prefix cockpit/ui ci && npm --prefix tests/ui ci`, puis Chrome installé ou `npx --prefix tests/ui playwright-core install chromium`. Sans cela la partie est sautée, et le bilan le signale (`⚠ non vérifié`). `UI_DEBUG=1` affiche l'écran au moment d'un échec.
- Les tests tournent aussi sous macOS : bash 3.2, `awk` et `sed` BSD. Pas de `sed -i`, de `date -d`, de `wc -l` comparé à un nombre ni de `case` dans `$(…)` ; les fonctions `sed_i`, `date_plus`, `wc` et `paste` de `tests/run.sh` couvrent les écarts.
- **Où écrire un test** : `tests/run.sh` lance les parties en parallèle et porte les fonctions communes (`check`, `journey`, `new_mac`, `has`…) ; chaque partie a son fichier dans `tests/parties/` (`01-config.sh` … `07-interface.sh`), chargé par `run.sh`. Un parcours va dans la partie qui a déjà le Mac qu'il lui faut.
- **Un parcours du cockpit lent ou instable** : `DOTFILES_COCKPIT_TRACE=/tmp/trace.tsv` note la durée de chaque requête du serveur, et `UI_DEBUG=1` affiche le texte de la page au moment d'un échec.

## Où est quoi

| Emplacement | Contenu |
|---|---|
| `home/` | Fichiers déployés par chezmoi (`dot_zshrc` → `~/.zshrc`…) |
| `home/dot_local/bin/` | Commandes `dotfiles`, `secret`, assistants d'identifiants (git, Docker, MCP), générateur |
| `home/dot_config/dotfiles/profiles/` | Profils Claude Code et opencode (fusionnés dans leur config) |
| `home/dot_config/dotfiles/garde-fous/` | Interdictions ajoutées à tous les profils opencode |
| `home/dot_local/lib/dotfiles/common.sh` | Fonctions partagées |
| `home/dot_local/lib/dotfiles/contexte.py` | Règles du dépôt de contexte (faits, skills, lint, contrôles), en bibliothèque standard et sans sortie, partagées par `dotfiles brain` et le cockpit ([ADR 0005](adr/0005-cockpit-architecture.md)) |
| `home/dot_local/lib/dotfiles/brain-template/` | Modèle de départ du dépôt de contexte (`AGENTS.md`, `conventions.md`, skills `ingest`, `lint`, `query`, `adr`), posé sur un dépôt vide par `brain init` et `brain scaffold` ; seule copie des skills ([ADR 0006](adr/0006-brain-local-puis-distant.md)) |
| `home/dot_local/lib/dotfiles/cockpit/` | Serveur du cockpit (paquet Python, bibliothèque standard) : `security`, `store`, `api`, `propositions`, `ecriture`, `server` ; lancé par `dotfiles-cockpit` ([ADR 0005](adr/0005-cockpit-architecture.md)) |
| `cockpit/ui/` | Interface du cockpit : TypeScript sans framework, compilée par esbuild à `dotfiles module add cockpit`. Hors de `home/` : chezmoi ne la déploie pas |
| `home/.chezmoiscripts/` | Script relancé quand ta config change |
| `install.sh`, `home/dot_config/dotfiles/Brewfile.socle` | Installation, socle d'outils |
| `home/dot_local/bin/executable_dotfiles` | Point d'entrée : aide, aiguillage des commandes. Les commandes sont dans `home/dot_local/lib/dotfiles/cmd/`, un fichier par sujet (comptes, outils IA, réglages, paquets, état, export, menu, modules, mise à jour, hooks des projets, divers), tous chargés au démarrage |
| `.github/workflows/` | `ci.yml` et `ci-macos.yml` : la CI des deux dépôts (voir [CI](#ci)) ; `version.yml` : la release du dépôt public et la formule du tap ; `scripts/formule-tap.sh` : cette formule |
| `publication/` | `publier.sh` : une version vers le dépôt public (voir [Publier une version](#publier-une-version)) |
| `tests/` | `run.sh` (orchestration, fonctions communes), `shellcheck.sh`, `parties/` (un fichier par partie), `mock/` (faux trousseau, chezmoi, curl, brew, npm, age…), `ui/` (parcours navigateur) |
| `docs/` | Documentation : `commandes.md` (référence), guides par sujet (`outils-ia.md`, `brain.md`, `cockpit.md`), `securite.md`, `incident.md`, `depannage.md`, `personnaliser.md`, `quitter.md`, `contribuer.md` |
| `NOUVEAUTES.md` | Ce qui change pour l'utilisateur, par jour : `dotfiles update` et la barre des menus l'affichent |
| `home/dot_config/git/hooks/` | Hooks git globaux (gitleaks au commit, puis ceux du dépôt) ; `home/dot_config/husky/init.sh` : le relais vers eux depuis les projets husky 9 |
| `docs/adr/` | Décisions techniques (une par fichier, numérotées) |
| `docs/charte-graphique.md` | Charte graphique de l'interface du cockpit : jetons, thèmes, composants, règles |

### Interface du cockpit

Une seule dépendance de développement (esbuild) et un fichier verrou, `cockpit/ui/package-lock.json`, qui doit être commité : `dotfiles module add cockpit` compile avec `npm ci --ignore-scripts` et refuse de continuer sans lui. Après un changement de `package.json` : `npm install --package-lock-only --ignore-scripts` dans `cockpit/ui`.

```bash
cd cockpit/ui
npm test            # les rares règles qu'aucun parcours n'atteint (src/*.test.ts), Node 22.18 ou plus
tsc --noEmit -p .   # types ; typescript n'est pas une dépendance du projet (global, mise ou npx typescript)
```

L'API du serveur est testée dans la partie `cockpit` (`tests/parties/06-cockpit.sh`), avec un faux dépôt git (en-têtes, jeton, démarrage) et un faux esbuild ; la partie `interface` compile la vraie et la parcourt dans un navigateur. `tests/ui/` a son propre `package.json` : ses dépendances ne s'installent pas avec le module. L'interface n'insère jamais de HTML venu du contenu (`textContent` seulement) : un test le vérifie.

Sur le Mac de chacun, et non versionnés :

- `~/.config/chezmoi/chezmoi.toml` : la config, source de vérité ;
- le trousseau `work-secrets` : les jetons ;
- `~/.local/state/dotfiles/` : les dates d'expiration (`expiry.tsv`), le journal d'accès aux jetons (`acces.log`), l'usage des skills et le coût des revues, sans aucun secret ;
- les fichiers générés : `~/.config/dotfiles/Brewfile` (socle + catalogue), `~/.config/git/accounts*`, `~/.config/zsh/generated/`, `~/.config/mise/conf.d/`, et les serveurs MCP dans `~/.claude.json` et `opencode.json`.
- ta config Claude Code : `~/.claude` (transportée par l'export).
