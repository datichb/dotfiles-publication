# ADR 0001 — Un Mac déclaratif : catalogue d'outils, dérive et nettoyage

- Statut : accepté
- Date : 2026-12-08

## Contexte

`dotfiles` installe aujourd'hui un socle figé (`Brewfile`) puis gère comptes, jetons, outils IA et langages à partir d'une source de vérité unique : la section `[data]` de `~/.config/chezmoi/chezmoi.toml`.

Tout ce qui est installé ensuite à la main (`brew install`, `npm i -g`, apps glissées dans `/Applications`) échappe à l'outil :

- rien ne dit ce qui a été installé, ni pourquoi ;
- les dépendances tirées par Homebrew restent quand l'outil qui les a demandées part ;
- les apps désinstallées laissent des dossiers dans `~/Library` et des agents de lancement ;
- à la réinstallation du Mac, la liste des outils est à reconstituer de mémoire.

On veut un outil unique qui décrit le Mac voulu, compare en continu avec le Mac réel, et nettoie l'écart sur demande.

## Décision

### 1. Le catalogue vit dans la config, comme les comptes

`[data]` gagne une liste `apps`, non versionnée (comme `accounts`) :

```toml
[[data.apps]]
name = "firefox"
source = "cask"          # brew, cask, npm, pypi (pipx), cargo

[[data.apps]]
name = "prettier"
source = "npm"
account = "npm-perso"    # facultatif : connexion utilisée par l'outil (§5)

[[data.ignored]]         # installé à la main, toléré : plus jamais signalé
name = "wget"
source = "brew"
```

`dotfiles-generate` en tire :

- `~/.config/dotfiles/Brewfile` : socle du dépôt + entrées `brew`, `cask` ;
- `~/.config/mise/conf.d/50-apps.toml` : les CLI `npm:`, `pypi:` (nouveau nom du backend `pipx:` de mise), `cargo:` via les backends de mise, déjà utilisé pour les langages. Une seule mécanique d'installation et de version pour les CLI, au lieu de `npm -g`, `pipx` et `cargo install` chacun dans son coin.

Le `Brewfile` du dépôt reste le **socle** (déplacé dans `home/dot_config/dotfiles/Brewfile.socle` pour être déployé sur la machine) : il apparaît dans `app list` marqué « socle », n'est jamais proposé à la suppression par `clean` et ne peut pas être retiré par `app remove` (l'outil en a besoin pour fonctionner).

Les apps installées hors Homebrew (`.dmg`, App Store) **ne sont pas gérées** : ni installées, ni signalées comme non déclarées. Elles comptent quand même comme installées pour la détection des restes (§2), sinon leurs dossiers dans `~/Library` passeraient pour des résidus.

Commandes : `dotfiles app add <nom> [--cask|--npm|--pipx|--cargo]`, `app remove`, `app list`, `app adopt` (déclare un outil déjà installé).

### 2. La dérive se mesure, elle ne se corrige pas seule

`dotfiles status` compare le déclaré et le réel, par rubrique :

| Rubrique | Source |
|---|---|
| Déclarés absents | catalogue vs `brew list`, `mise ls` |
| Installés non déclarés | `brew leaves --installed-on-request`, casks, `mise ls` |
| Dépendances orphelines | `brew autoremove --dry-run` |
| Résidus | `~/Library/{Application Support,Caches,Preferences,Containers,LaunchAgents}` sans app installée correspondante (identifiant de bundle) |
| Jetons | `secret audit` existant |
| Espace récupérable | `brew cleanup --dry-run`, caches npm/pip/cargo |
| Mises à jour | `brew outdated`, `mise outdated` |

`dotfiles status --json` expose le même contenu pour la barre des menus.

### 3. Nettoyer = montrer, puis confirmer

`dotfiles clean` reprend les rubriques de `status` et propose, élément par élément ou par rubrique : **supprimer**, **adopter** (l'ajouter au catalogue) ou **ignorer** (l'ajouter à `[[data.ignored]]`, même forme que le catalogue ; `dotfiles app unignore` pour revenir en arrière). `--dry-run` n'affiche que le plan.

- Paquets : `brew uninstall`, puis `brew autoremove`.
- Résidus : **déplacés dans la Corbeille**, jamais supprimés directement. La détection est heuristique, la Corbeille rend l'erreur réparable.
- Un agent de lancement est d'abord déchargé (`launchctl bootout`), puis mis à la Corbeille.

Aucune suppression sans confirmation, pas de mode strict.

### 4. Barre des menus : SwiftBar, alimentée par un cache

Un plugin SwiftBar affiche une pastille (vert : rien à signaler ; orange : dérive ou jeton bientôt expiré ; rouge : jeton expiré) et le détail au clic, avec les actions `status`, `clean` (dans un terminal) et « rafraîchir ».

Les appels Homebrew sont lents : le plugin lit `~/.local/state/dotfiles/status.json`. Ce fichier est recalculé par un agent de lancement toutes les heures, après chaque `dotfiles app …`/`clean`, et à la demande. SwiftBar devient une app du catalogue (`cask`), installée seulement si on active la barre des menus. Le dossier de plugins de SwiftBar n'est réglé que s'il est vide (préférence `PluginDirectory`) ; sinon le plugin y est ajouté par un lien symbolique, retiré par `menubar off`. Le réglage `menubar = true` est dans `[data]`, donc dans l'export.

### 5. Connexions des outils : le modèle des comptes, généralisé

Un type de compte générique `service` rejoint `github`, `gitlab`, `litellm`, `bedrock` :

```toml
[[data.accounts]]
name = "npm-perso"
type = "service"
env = "NPM_TOKEN"        # variable attendue par l'outil
tools = ["npm", "pnpm"]  # commandes qui la reçoivent
```

Le jeton reste dans le trousseau `work-secrets`. `dotfiles-generate` crée une fonction zsh par commande listée, qui exporte la variable **seulement pour cette commande** (comme `gh` et `glab` aujourd'hui). `doctor`, `audit` et l'alerte d'expiration couvrent ces comptes sans travail en plus.

**Mise en œuvre (premier cas : ghcr.io).** Quand l'outil a son propre mécanisme d'identifiants, on s'y branche plutôt que d'exporter une variable : pour Docker, un assistant `docker-credential-dotfiles` déclaré dans `credHelpers`, qui choisit le compte selon le dossier comme `git-credential-secret`. Type de compte `ghcr`, champ `link` = compte git dont le dossier s'applique (vide = partout). Pour les outils qui ne lisent qu'une variable, le type `service` (champs `env`, `tools`, `link`) : la variable est posée en `local -x` dans la fonction zsh générée, donc seulement pendant la commande, et seulement dans le dossier lié (ou partout) — pas de repli sur « le seul compte existant », contrairement à git et ghcr, pour ne jamais exposer un jeton hors de son dossier.

### 6. Réinstallation : exporter la config, pas les secrets

La config n'est pas versionnée, elle doit donc survivre au formatage :

- `dotfiles export [fichier]` : `[data]` sans aucun secret (catalogue, comptes, réglages, `ignore`), dans un fichier que l'utilisateur range où il veut (NAS, clé, cloud) ;
- `install.sh --from <fichier>` : rejoue l'export sans poser de question, installe tout le catalogue, puis demande seulement les jetons. La liste n'est pas versionnée dans le dépôt.

## Conséquences

- Les scripts restent en bash 3.2 et passent par `tests/run.sh` ; il faut de nouveaux simulateurs (`brew`, `mise`, `launchctl`).
- `brew install` à la main reste possible : l'outil le signale comme non déclaré, on l'adopte ou on le retire.
- La détection des résidus produira des faux positifs (dossiers partagés entre apps, noms qui ne suivent pas l'identifiant de bundle) : d'où la Corbeille et la liste des ignorés.
- Hors périmètre : apps installées hors Homebrew (`.dmg`, App Store), réglages macOS (`defaults`).

## Alternatives écartées

- **`brew bundle cleanup --force` sur un Brewfile versionné** : simple, mais supprime sans montrer et oblige à versionner la liste perso.
- **nix-darwin** : vraiment déclaratif, mais change tout l'outillage et la courbe d'apprentissage est forte.
- **Une app menu bar native** : plus jolie, mais un second code à maintenir ; SwiftBar réutilise `dotfiles status --json`.
