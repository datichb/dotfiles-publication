# Toutes les commandes

[← README](../README.md)

Les deux commandes affichent aussi leur aide : `dotfiles help` et `secret help`. Pour une seule commande : `dotfiles help <commande>` ou `dotfiles <commande> --help` (une sous-commande absente ou inconnue affiche aussi cette aide-là). Une faute de frappe propose la commande la plus proche (« tu voulais dire « account » ? »).

**Complétion** (zsh) : Tab complète les commandes, sous-commandes et options de `dotfiles` et `secret`, et les noms (comptes, casquettes, outils, apps, serveurs MCP, secrets, écrans du cockpit). Les commandes viennent de l'aide, les noms de ta config : rien n'est lu dans le trousseau. Pour un script : `dotfiles __complete <mots…>`.

**Questions** : une question oui/non redemande si la réponse n'est ni oui ni non. Un choix dans une liste (type de compte, langage…) accepte le numéro ou le nom ; avec fzf dans un terminal, la liste se filtre au clavier. Dans un terminal, `account remove`, `tool remove`, `runtime remove`, `app remove`, `mcp remove` et `secret rm` sans nom proposent la liste ; dans un script, ils affichent leur usage.

**Dans cette page**

- `dotfiles` : [Comptes](#comptes) (et jeton des agents, hooks des projets) · [Commits signés](#commits-signés) · [Catalogue d'outils](#catalogue-doutils-homebrew) · [État du Mac](#état-du-mac) · [Barre des menus](#barre-des-menus) · [Mises à jour](#mises-à-jour) · [Réinstallation](#réinstallation) (export, comparer deux Macs) · [Images Docker](#images-docker-privées-ghcrio) · [Jeton pour un autre outil](#jeton-pour-un-autre-outil-service) · [Outils IA](#outils-ia) · [Serveurs MCP](#serveurs-mcp-claude-code-et-opencode) · [Modules](#modules-facultatifs) · [Brain](#brain-module-brain) · [Cockpit](#cockpit-module-cockpit) · [Casquettes](#casquettes-module-brain) · [Langages](#langages-via-mise) · [Réglages](#réglages) · [Divers](#divers) (`ici`, `incident`, `bench`…)
- [Réglages macOS](#réglages-macos) : `dotfiles pref`
- [`secret`](#secret) : le trousseau
- [Utiliser dotfiles dans un script](#utiliser-dotfiles-dans-un-script) : `--json`, codes de sortie, `--yes`

## `dotfiles`

### Comptes

| Commande | Rôle |
|---|---|
| `dotfiles account add [--type T] [--casquette C] [--no-apply]` | Ajoute un compte (`github`, `gitlab`, `ghcr`, `service`, `litellm`, `bedrock`). Avec le module brain et des casquettes, demande aussi sa casquette (vide = commun) |
| `dotfiles account list [--json]` | Liste les comptes et l'expiration de leur jeton ; le jeton des agents a sa ligne « ↳ agents » sous son compte |
| `dotfiles account agent <compte> [--retirer]` | Jeton réduit pour les agents IA d'un compte GitHub ou GitLab, rattaché à ce compte : même dossier, même login, aucun second compte ([ADR 0016](adr/0016-jeton-agent-rattache.md)). Saisie masquée, expiration et droits lus chez l'hébergeur ; rangé sous `<compte>--agent`, suivi dans `status` et renouvelable par `token renew <compte>--agent`. `--retirer` l'enlève. Un ancien compte agent (`agent_account`) est converti sans ressaisie, ici ou à la prochaine `dotfiles update` ; son dossier est supprimé s'il est vide |
| `dotfiles account remove <nom>` | Retire un compte (son dossier n'est supprimé que si tu confirmes). Sa clé de signature et sa phrase de passe sont proposées à la suppression (non par défaut ; oui par défaut dans `casquette quitter`), pense à la retirer aussi chez l'hébergeur. Le jeton de ses agents part avec lui |
| `dotfiles clone <adresse> [--compte <nom>]` | Clone un dépôt **dans le dossier du bon compte** : d'après l'hôte, puis le propriétaire (celui dont l'identifiant est le propriétaire du dépôt) ; s'il y a un doute, la liste des comptes est proposée. Accepte `https://hôte/propriétaire/dépôt`, `git@hôte:propriétaire/dépôt` (cloné en https, avec le jeton du trousseau), ou `propriétaire/dépôt` pour GitHub ; les sous-groupes GitLab sont gérés. Affiche ensuite le compte, l'identité, la signature et la casquette qui s'appliquent |
| `dotfiles move <dossier> <compte> [-y]` | Range un dépôt mal placé dans le dossier d'un compte. Montre le travail en cours (fichiers modifiés, branches non poussées, stash), déplacé tel quel ; la réponse par défaut est alors non. Les commits déjà faits gardent leur ancienne identité |
| `dotfiles hooks [list]` | Les dépôts de `~/workspace` qui ont leurs propres hooks (husky) : actifs avec gitleaks relayé, inactifs sur ce Mac, ou masquant gitleaks |
| `dotfiles hooks activer [dossier] [--retirer]` | Active les hooks husky 9 d'un projet sans rien changer à ce qu'il versionne ([ADR 0017](adr/0017-hooks-des-projets.md)) : le husky du projet s'il est installé, sinon husky pour ce projet seulement (`mise.local.toml`, exclu par `.git/info/exclude`, avec node s'il manque). Les hooks de dotfiles (gitleaks) passent avant, par le relais `~/.config/husky/init.sh`. Prévient si les hooks lancent `npx`, `npm`… sans `node_modules` sur le Mac (projet conteneurisé). `--retirer` défait tout ce qu'il a posé. husky 8 : refusé |

### Commits signés

| Commande | Rôle |
|---|---|
| `dotfiles sign on <compte>` | Crée une clé SSH de signature pour ce compte git (si besoin), puis signe ses commits et ses tags. Affiche la clé publique (copiée dans le presse-papiers) et l'adresse où la déclarer |
| `dotfiles sign off <compte>` | Arrête de signer ; propose de supprimer la clé |
| `dotfiles sign list` | Comptes git, signature activée ou non, empreinte de la clé |

- **Marche en HTTPS** : la clé ne sert qu'à signer, jamais à se connecter. Déclare-la comme clé de **signature** : GitHub, Settings › SSH and GPG keys › New SSH key, type « Signing Key » ; GitLab, Preferences › SSH Keys, usage « Signing ». Tant qu'elle ne l'est pas, les commits apparaissent « Unverified ».
- **Rien à taper** : la clé (`~/.ssh/dotfiles-sign-<compte>`) est chiffrée par une phrase de passe aléatoire rangée dans le trousseau. À chaque commit, `dotfiles-ssh-sign` la fournit à `ssh-keygen`. Trousseau verrouillé : le commit échoue avec « secret unlock ».
- **Un Mac, une clé** : la clé privée ne voyage pas dans l'export. Sur un nouveau Mac, `dotfiles import` en crée une nouvelle pour chaque compte qui signe : déclare-la aussi chez l'hébergeur.
- `git log --show-signature` vérifie localement les signatures de tes propres clés (`~/.config/git/allowed_signers`).

### Catalogue d'outils (Homebrew)

Ce que tu installes passe par le catalogue : l'outil sait ce que tu as voulu, et donc ce qui traîne. Le **socle** (git, chezmoi, mise…) vient du dépôt et ne peut pas être retiré. La formule `dotfiles` (installé par Homebrew) n'est pas un outil du catalogue : `app add`, `app remove` et `app adopt` la refusent, elle ne compte pas dans les outils hors catalogue, et elle se met à jour par `dotfiles update`.

| Commande | Rôle |
|---|---|
| `dotfiles app add <nom> [--cask\|--formula]` | Installe un outil et l'ajoute au catalogue. Sans option, formule ou app est détecté (question si les deux existent, ex. `docker`) |
| `dotfiles app remove <nom> [--cask\|--formula]` | Le désinstalle, le retire du catalogue et propose de retirer les dépendances devenues inutiles |
| `dotfiles app list` | Socle et catalogue avec leur état, et le nombre d'outils installés hors catalogue |
| `dotfiles app adopt [<nom>]` | Déclare ce qui a été installé à la main (`brew install`) : un outil précis, ou la liste complète, un par un |
| `dotfiles app sync` | Installe ce qui manque du socle et du catalogue (`brew bundle --no-upgrade`) |
| `dotfiles app ignore <nom>` · `app unignore <nom>` | Ne plus signaler un outil installé hors catalogue, ou annuler |

Un `brew install` direct reste possible : `dotfiles app adopt` le rattrape.

**Outils en ligne de commande npm, Python et Rust.** Ils passent par [mise](https://mise.jdx.dev) plutôt que par `npm i -g`, `pipx` ou `cargo install` : chaque outil a sa propre installation, indépendante de la version de Node ou de Python du moment, et ta config les liste.

```bash
dotfiles app add npm:prettier            # ou : dotfiles app add prettier --npm
dotfiles app add black --pipx            # paquet Python (backend « pypi » de mise, via uv ou pipx)
dotfiles app add tokei --cargo           # crate Rust
dotfiles app add npm:@biomejs/biome      # paquet npm avec un scope
```

- Prérequis : Node pour la plupart des CLI npm (`dotfiles runtime add node`), uv ou pipx pour Python (`dotfiles runtime add uv`), Rust pour cargo (`dotfiles runtime add rust`). S'il en manque un, l'outil te propose de l'ajouter (sans terminal, il te prévient seulement).
- Ils sont écrits dans `~/.config/mise/conf.d/50-apps.toml` (généré) et installés par `mise install`, que lance aussi `dotfiles app sync`.
- Un paquet installé à la main avec `npm i -g` apparaît « hors catalogue (npm -g) » ; l'adopter le fait passer sous mise et retire la copie globale.

### État du Mac

| Commande | Rôle |
|---|---|
| `dotfiles status` | **L'état de ce Mac** (à lancer souvent) : ce qui s'écarte de ta config : outils déclarés absents, installés hors catalogue, dépendances orphelines, jetons expirés ou bientôt, espace récupérable (Homebrew, caches, anciennes versions mise : voir ci-dessous), ce qui démarre avec ta session (chaque agent de `~/Library/LaunchAgents` rattaché à son app, à un service Homebrew ou à dotfiles ; les inconnus nommés, les orphelins renvoyés à `clean`), mises à jour (paquets, et nouvelle version de dotfiles sur le dépôt) |
| | Les deux finissent par le même verdict : « ✓ Rien à faire », « ⚠ N points à regarder » ou « ✗ N points à traiter », et renvoient l'un à l'autre en une ligne |
| `dotfiles status --json` | Le même état en JSON (enregistré aussi dans `~/.local/state/dotfiles/status.json`) |
| `dotfiles status --cached [--max-age MIN]` | Réutilise le dernier calcul s'il a moins de MIN minutes (60 par défaut) : instantané |
| `dotfiles clean` | Passe chaque écart en revue : pour un outil hors catalogue, **supprimer**, **adopter**, **ignorer** pour de bon ou passer ; puis les dépendances orphelines **une par une** (retirer, garder au catalogue, ignorer, passer) ; puis l'espace récupérable, poste par poste ; puis les **restes d'apps désinstallées** (voir ci-dessous) ; et l'installation des outils déclarés absents. Chaque action demande ton accord |
| `dotfiles clean --dry-run` | Montre ce que `clean` proposerait, sans rien demander ni modifier |

**Restes d'apps.** `status` et `clean` repèrent, dans `~/Library/{Application Support,Caches,Preferences,Containers,LaunchAgents}`, les dossiers et fichiers nommés par un identifiant de bundle (`com.éditeur.app`) dont aucune app installée (`/Applications`, `~/Applications`) ne porte l'identifiant. Un agent de lancement n'est signalé que si le programme qu'il lance n'existe plus. Les apps d'Apple, les agents Homebrew et les noms libres (`Slack`…) sont écartés. La détection est une heuristique : `clean` propose **[c]** la Corbeille (le reste est déplacé, jamais supprimé ; un agent est d'abord déchargé par `launchctl bootout`), **[i]** ignorer pour de bon (`dotfiles app unignore Caches/com.exemple.app` pour revenir en arrière) ou **[p]** passer. Une app installée hors de ces dossiers sera prise pour absente : ignore ses restes.

Le verdict final : **✓ Mac propre**, **⚠ des points à regarder** (outil hors catalogue ou déclaré absent, jeton qui expire sous 14 jours) ou **✗ à traiter** (jeton expiré). Les dépendances orphelines, l'espace récupérable et les mises à jour sont des informations : ils ne changent pas le verdict. `status` ne modifie rien.

**Espace récupérable** : ce que `clean` peut libérer, poste par poste (à partir de 1 Mo).

| Poste | Mesuré | Nettoyé par `clean` avec |
|---|---|---|
| Homebrew | ce qu'annonce `brew cleanup --dry-run` (anciennes versions, téléchargements) | `brew cleanup` |
| npm | `~/.npm/_cacache` | `npm cache clean --force` |
| yarn | `~/Library/Caches/Yarn` (Yarn 1) | vidage du dossier |
| yarn-berry | `~/.yarn/berry/cache` (cache global de Yarn 2+) | vidage du dossier |
| pnpm | le magasin (`pnpm store path`) | `pnpm store prune` : ne retire que ce qu'aucun projet n'utilise, donc la taille affichée est un maximum |
| corepack | `~/.cache/node/corepack` | vidage du dossier |
| pip, cargo | `~/Library/Caches/pip`, `~/.cargo/registry/cache` | `pip3 cache purge`, vidage du dossier |
| mise | les versions qu'aucun projet connu n'utilise plus (`mise prune --dry-run`), listées | `mise prune` ; une version retirée se réinstalle avec `mise install` |

Les `node_modules` des projets ne sont pas comptés : ils appartiennent aux projets.

**Dépendances orphelines** : Homebrew note si chaque paquet a été installé à ta demande ou comme dépendance. Une dépendance dont plus aucun paquet installé n'a besoin est orpheline (`brew autoremove --dry-run`). Homebrew ignore en revanche ce qui l'utilise hors de Homebrew : dotfiles cherche donc les bibliothèques Homebrew liées par les langages installés par mise (Ruby, Python…), les signale (« utilisée par ruby@3.3.0 ») et propose de les **garder** par défaut. Pour les autres, Entrée les retire. Garder ou ignorer une orpheline la marque comme installée à ta demande (`brew tab --installed-on-request`).

### Barre des menus

| Commande | Rôle |
|---|---|
| `dotfiles menubar on` | Installe [SwiftBar](https://github.com/swiftbar/SwiftBar) (ajouté au catalogue), y branche le plugin de dotfiles et un agent qui recalcule l'état toutes les heures |
| `dotfiles menubar off` | Retire l'agent et le plugin ; SwiftBar reste installé (`dotfiles app remove swiftbar` pour l'enlever) |
| `dotfiles menubar refresh` | Recalcule l'état maintenant |

- **L'icône** : une coche quand le Mac est propre ; un triangle orange avec le nombre de points à regarder (dérive, jeton qui expire) ; un octogone rouge si un jeton a expiré.
- **Aucune demande du trousseau en arrière-plan** : l'agent horaire (et à l'ouverture de session) ne fait ni `git fetch` (git lirait ton jeton) ni sondage des trousseaux ; il recalcule le local et garde le dernier état connu du dépôt distant et des casquettes. Le dépôt distant n'est interrogé que par `dotfiles status`, `dotfiles update` ou « Rafraîchir » dans le menu. Après une mise à jour de dotfiles, `dotfiles menubar on` réécrit l'agent (variable `DOTFILES_BACKGROUND`) ; sans cela il est déjà reconnu à son nom.
- **Le menu** reprend `dotfiles status` ; chaque ligne ouvre la commande qui règle le point (`dotfiles clean`, `secret set <compte>`…). Le sous-menu des mises à jour propose « Tout mettre à jour » ou un paquet précis.
- **Brain** (seulement avec le module `brain` ; sinon rien n'apparaît) : `dotfiles status` et le menu montrent l'état du contexte partagé : fichiers en conflit, dernière synchronisation échouée, commits à récupérer ou à pousser (`dotfiles brain sync`), propositions de la revue à relire (branches `revue/…` pas encore fusionnées et notes de `inbox/` ; le lien ouvre l'écran *À relire* du cockpit si le module est là, sinon les pull requests si le dépôt de contexte est en `https://`). Pour chaque casquette : trousseau présent ou absent (`secret init <casquette>`), secrets manquants (`secret set <nom>`, sans rien lire : un trousseau verrouillé ne déclenche aucune invite). Actions : **Déverrouiller <casquette>**, **Mettre à jour dotfiles**. Une ligne grise « Agents : N lecture(s) de jeton aujourd’hui » détaille quel agent a fait lire quel jeton (`secret journal`). Conflits, synchronisation échouée, secret ou trousseau manquant font passer l'icône à l'orange. Avec le module `cockpit`, le menu propose **Ouvrir le cockpit** (dans un terminal : Ctrl-C l'arrête). L'état de verrouillage d'un trousseau n'est pas affiché : macOS ne permet pas de le lire sans invite.
- **Fraîcheur** : le plugin ne fait que lire le dernier état calculé, il est instantané. L'état est recalculé toutes les heures, et tout de suite après `dotfiles app add/remove`, `clean`, `upgrade`, `status` et `import`.
- Si SwiftBar a déjà un dossier de plugins, le plugin y est ajouté par un lien ; sinon `~/.config/dotfiles/swiftbar` devient son dossier de plugins.
- Le réglage suit l'export : après `install.sh --from`, la barre des menus est réactivée.

### Mises à jour

| Commande | Rôle |
|---|---|
| `dotfiles update [-y] [--no-verify]` | Met à jour dotfiles lui-même : récupère le dépôt, **vérifie la signature de chaque nouveau commit** ([détails](securite.md#signature-des-commits-à-la-mise-à-jour)), affiche ce qui change pour toi (les lignes ajoutées à [`NOUVEAUTES.md`](../NOUVEAUTES.md), sinon la liste des commits), avance (avance rapide seulement), montre l'aperçu (`chezmoi diff`), puis `chezmoi apply` après ton accord (`-y` : sans demander). Si tu refuses, le dépôt revient où il était : aucune autre commande n'appliquera la mise à jour sans te l'avoir montrée. Refuse si un commit n'est pas de confiance, si le dépôt a des modifications locales, n'est pas sur `main` ou a divergé. `--no-verify` : sans vérification, après relecture. Depuis le terminal (zsh), le shell se recharge tout seul (`exec zsh`) une fois la mise à jour appliquée, sauf si des tâches tournent en arrière-plan ou avec `DOTFILES_NO_RELOAD=1`. **Installé par Homebrew** ([ADR 0020](adr/0020-livraison-homebrew.md)) : `brew update`, la nouvelle version du tap (question avant `brew upgrade`), ce qui change pour toi, l'aperçu puis l'application ; chaque version est vérifiée par son empreinte, pas de `--no-verify`. Un aperçu refusé laisse ce Mac sur la version d'avant jusqu'au prochain `update`. |
| `dotfiles update --revenir [-y]` | Revient à la version d'avant la dernière mise à jour (montre ce que tu perds, d'après `NOUVEAUTES.md`, sinon les commits retirés, puis `chezmoi apply`). Utile si `chezmoi apply` échoue en cours de route ou si la nouvelle version casse quelque chose. Les mises à jour sont alors suspendues (`status` et la barre des menus le disent) jusqu'au prochain `dotfiles update`, qui repropose la version écartée. Un seul retour à la fois Installé par Homebrew : réapplique la version gardée avant le dernier `brew upgrade`. |
| `dotfiles update --vers-homebrew [-y]` | Passe d'un clone du dépôt au mode Homebrew ([ADR 0020](adr/0020-livraison-homebrew.md)) : installe la formule si besoin (`brew install datichb/tap/dotfiles`) et l'épingle, fait pointer la config vers sa copie, montre l'aperçu puis applique. Un refus laisse dotfiles sur ton clone ; le clone n'est jamais touché |
| `dotfiles trust [init [--force]]` | Montre (ou fige) les clés de confiance de ce Mac : tes clés de signature SSH et la clé de GitHub (mode dépôt ; installé par Homebrew, les versions sont vérifiées par la formule du tap) |
| `dotfiles upgrade [<paquet>]` | Sans argument : `brew upgrade` puis `mise upgrade`. Avec un nom : ce paquet Homebrew seulement. Puis état à jour. Jamais dotfiles lui-même, épinglé quand il est installé par Homebrew : c'est `dotfiles update` |

### Réinstallation

| Commande | Rôle |
|---|---|
| `dotfiles export [fichier] [--chiffre] [--force]` | Écrit la section `[data]` de ta config (comptes, outils IA, serveurs MCP, langages, catalogue, ignorés) dans un fichier, avec ta config Claude Code (voir ci-dessous), **sans aucun jeton**. Refuse d'exporter si la config ou `~/.claude` contient quelque chose qui ressemble à un secret (mêmes motifs que le dépôt de contexte : jetons, clés privées, JWT, « mot de passe : valeur » ; le fichier et la ligne sont donnés). `--chiffre` : chiffré avec age et une phrase de passe (`.toml.age`), pour un cloud ou un NAS partagé. Sans fichier : dans le dossier réglé, sinon le dossier courant. `status` et la barre des menus rappellent un export de plus de 30 jours |
| `dotfiles set export dossier <chemin>` | Dossier des exports sans nom de fichier (`""` : le dossier courant) |
| `dotfiles compare <export\|mac> [--aligner]` | Ce qui diffère entre ce Mac et un export (chiffré ou non) ou un autre Mac suivi : catalogue, langages, serveurs MCP, outils IA, réglages macOS (et noms des comptes pour un export). `+` seulement ici, `−` seulement là-bas, `≠` valeur différente. `--aligner` : une question par élément qui n'est que là-bas (outil, langage, réglage) ([ADR 0014](adr/0014-plusieurs-macs.md)) |
| `dotfiles import <fichier>` | Rejoue un export sur ce Mac (un export chiffré est déchiffré avec sa phrase de passe, dans un fichier temporaire retiré à la fin) : remplace la config (après confirmation si elle n'est pas vide), restaure la config Claude Code, demande les jetons absents du trousseau (comptes et serveurs MCP), installe Claude Code / opencode, le catalogue et les langages |
| `dotfiles uninstall [--avec-jetons]` | Retire dotfiles de ce Mac, étape par étape et avec accord ([Quitter dotfiles](quitter.md)) : propose d'abord un export, retire les modules et la barre des menus, ne retire des réglages de Claude Code, d'opencode et de Docker que ce que dotfiles y a posé (les tiens restent), retire `~/.zshrc`, `~/.gitconfig` et les commandes en remettant les versions d'avant l'installation (copies d'`install.sh`), puis liste ce qui reste. Jetons et clés de signature gardés ; `--avec-jetons` les efface après confirmation |
| `./install.sh --from <fichier>` | Installation complète d'un Mac neuf à partir d'un export, chiffré ou non : aucune question hors des jetons (et de la phrase de passe) |

**Config Claude Code transportée** : `CLAUDE.md`, `settings.json`, `keybindings.json` et les dossiers `skills/`, `commands/`, `agents/`, `hooks/`, `output-styles/` de `~/.claude`. L'historique des sessions et le reste de `~/.claude` restent sur le Mac. À l'import, si un de ces fichiers existe déjà avec un autre contenu, dotfiles demande avant de le remplacer et garde l'ancien dans `~/.claude/.avant-import/`.

### Images Docker privées (ghcr.io)

`dotfiles account add --type ghcr` enregistre un jeton pour le registre de conteneurs de GitHub, lié au dossier d'un compte git (comme les comptes git) ou valable partout (réponds `partout`).

- **Jeton** : GitHub Packages n'accepte que les jetons **classic**. Crée-en un avec seulement `read:packages` (lien proposé pendant l'ajout). `dotfiles doctor` vérifie qu'il a bien ce droit.
- **Fonctionnement** : `~/.docker/config.json` reçoit `"credHelpers": {"ghcr.io": "dotfiles"}`, le reste (Docker Desktop, autres registres) est gardé. À chaque `docker pull`, Docker appelle `docker-credential-dotfiles`, qui choisit le compte selon le dossier courant et lit le jeton dans le trousseau. Rien n'est écrit sur disque ; `docker login ghcr.io` est refusé (utilise `secret set <compte>`).
- **Règle de choix** : le compte lié au dossier courant ; sinon celui valable partout ; sinon le seul compte ghcr s'il n'y en a qu'un.
- **Limite** : Docker doit trouver `docker-credential-dotfiles` dans son `PATH`. Depuis le terminal c'est le cas ; une app lancée hors du terminal (IDE, interface de Docker Desktop) peut ne pas le voir.

### Jeton pour un autre outil (service)

Pour un outil qui lit son jeton dans une variable d'environnement (registre npm privé, CLI d'un hébergeur…) : `dotfiles account add --type service`.

```
Nom du compte (ex. npm-registre) : npm-perso
Variable attendue par l'outil : NPM_TOKEN
Commandes qui la reçoivent (séparées par des virgules) : npm, pnpm
Dossier du compte git où la fournir (« partout » pour tous les dossiers) [github-perso]
```

- Une fonction zsh est générée pour chaque commande (`~/.config/zsh/generated/services.zsh`) : la variable n'existe **que pendant la commande**, jamais dans le shell ni sur disque.
- Dans le dossier lié, c'est son jeton ; ailleurs, seulement un compte valable `partout` pour la même variable. Sinon, rien n'est fourni.
- Commandes refusées : celles que dotfiles gère déjà (`git`, `gh`, `glab`, `claude`, `opencode`…). Variables refusées : `PATH`, `HOME` et les autres variables sensibles.
- Exemple npm : dans le `.npmrc` du projet, `//registre.example/:_authToken=${NPM_TOKEN}`.
- Rouvre le terminal après l'ajout.

### Outils IA

Détails : [Outils IA](outils-ia.md).

| Commande | Rôle |
|---|---|
| `dotfiles tool add <claude-code\|opencode> [--no-apply]` | Installe et configure un outil. Le compte IA se choisit à chaque lancement (casquette du dossier, compte par défaut : `dotfiles ia`) ; la passerelle n'est demandée que s'il n'y a aucun compte IA (création), ou plusieurs sans défaut ni casquette pour trancher (repli) |
| `dotfiles tool list [--modeles]` | Outils configurés, avec le nombre de modèles déclarés ; `--modeles` les liste, un par ligne |
| `dotfiles tool remove <outil>` | Retire un outil |
| `dotfiles models [compte]` | Modèles proposés par une passerelle LiteLLM (par défaut : le compte utilisé dans ce dossier) |
| `dotfiles ia` | Comptes IA : celui utilisé ici (●), le défaut, ceux interdits ici |
| `dotfiles ia use <compte>` | Compte de la casquette du dossier courant (écrit sa passerelle) ; hors casquette ou sans brain : le défaut |
| `dotfiles ia default <compte>` | Compte des dossiers sans passerelle (un compte `commun`) ; `""` le retire. Ponctuel : `DOTFILES_GATEWAY=<compte> claude` |
| `dotfiles cache-test [modèle]` | Vérifie que la passerelle applique le cache de prompt (deux petits appels payants) |

### Serveurs MCP (Claude Code et opencode)

Détails et exemples : [Outils IA](outils-ia.md#serveurs-mcp).

| Commande | Rôle |
|---|---|
| `dotfiles mcp adopt` | Reprend les serveurs déjà configurés à la main dans Claude Code ou opencode : jetons en clair → trousseau, le reste dans ta config. Propose de supprimer les sauvegardes qui contenaient les jetons |
| `dotfiles mcp add <nom> [--var NOM=valeur]… [--secret NOM]… -- <commande> [arguments…]` | Serveur lancé par une commande. `--var` : variable ordinaire ; `--secret` : jeton demandé à l'invite masquée, rangé dans le trousseau, fourni dans `NOM` au démarrage du serveur |
| `dotfiles mcp add <nom> --url <adresse>` | Serveur distant ; la connexion (OAuth) se fait dans l'outil |
| `dotfiles mcp add <nom> --url <adresse> --header <Nom>[:<préfixe>]` | Serveur distant à jeton dans un en-tête (ex. `--header x-mcp-token`, `--header "Authorization: Bearer"`) : passe par `mcp-remote` |
| `--tools claude` ou `--tools opencode` | Limite un serveur à un seul outil (par défaut : les deux) |
| `dotfiles mcp list` | Serveurs déclarés, outils et état de leurs jetons |
| `dotfiles mcp remove <nom>` | Retire le serveur des deux outils, et ses jetons |

### Modules (facultatifs)

| Commande | Rôle |
|---|---|
| `dotfiles module list` | Modules actifs ou non |
| `dotfiles module add brain [--remote ADRESSE] [--account C] [--local] [--casquette NOM]` | Sans adresse : dépôt de contexte local avec un modèle de départ. Avec : clone ton dépôt privé, même vide ([Brain](brain.md#mettre-en-place)) |
| `dotfiles module add cockpit` | Compile l'interface (demande brain et npm) ; `dotfiles update` la recompile quand les sources changent |
| `dotfiles module remove brain` · `module remove cockpit` | Retire les liens et le hook (le dépôt reste), ou l'interface compilée. Retirer brain retire aussi le cockpit, qui en dépend |
| `dotfiles module refresh [--no-ask]` | Remet à niveau les modules actifs : liens, hooks et plugin opencode pour brain, interface si ses sources ont changé pour le cockpit. `dotfiles update` l'appelle seul. Si le plugin opencode a été réécrit et que son service tourne, propose de l'arrêter (`--no-ask` ou `update -y` : affiche seulement la commande) |

### Brain (module brain)

Le dépôt de contexte : mémoire, fiches, skills, revue. Explications : [Brain](brain.md).

| Commande | Rôle |
|---|---|
| `dotfiles brain status [--json] [--repo CHEMIN]` | Retard, conflits, liens, hook, branches à relire. `--repo` (aussi pour `compile`, `lint` et `check`) lit un autre clone que celui de la config |
| `dotfiles brain contexte [--json]` | Ce qu'une session charge dans ce dossier : consignes et mémoire chaude (et leur part du budget), fiche du projet, skills (noms et descriptions), serveurs MCP de la casquette et de `commun` (et ceux de `~/.claude.json`), avec une estimation en tokens ; la dernière revue (ce qu'elle a envoyé, puis les tokens consommés et son coût) et les revues du mois sur ce Mac, par casquette. Lecture seule. Les définitions d'outils des serveurs MCP ne se mesurent pas d'ici : `/context` dans Claude Code |
| `dotfiles brain sync` | Récupère les nouveautés, pousse les commits restés en local, régénère les configs si connecteurs ou casquettes ont changé ([Connecteurs](brain.md#connecteurs-partagés-entre-tes-mac-module-brain)) |
| `dotfiles brain remote <adresse> [--account C]` | Relie le dépôt local à un dépôt distant **vide**, pousse l'historique et le range dans le dossier du compte |
| `dotfiles brain scaffold [--casquette NOM] [--yes]` | Ajoute ce qui manque du modèle de départ (dont `<casquette>/projets`, `areas`, `journal`, `ressources`), sans rien écraser |
| `dotfiles brain refresh` | Remet à niveau liens, hooks et plugin opencode, sans rien cloner |
| `dotfiles brain merge [<branche> \| --all]` | Sans argument : branches de revue à relire. Avec : fusion `--no-ff`, refusée hors du périmètre de la revue |
| `dotfiles brain review --opencode-session <id\|last>` · `--transcript <fichier>` | Revue à la demande d'une session opencode ou de Claude Code ([détails](brain.md#revue-de-fin-de-session-curateur-et-mémoire-automatique)) |
| `dotfiles set brain runner claude-code\|opencode` · `set brain account <compte>` · `set brain model <modèle>` · `set brain owner <prénom>` | Réglages de la revue, propres à ce Mac (`owner` : comment la revue et les notes de session te nomment) |
| `dotfiles set brain machines on\|off` | Suivre ses autres Macs (dépôt de contexte distant) : `brain sync` écrit l'état de ce Mac dans `machines/<mac>.toml` (catalogue, langages, noms des serveurs MCP, outils IA, réglages ; jamais de compte ni de jeton), un commit seulement s'il change ; `status` montre l'écart avec chacun, `compare <mac>` le détaille |
| `dotfiles brain curate [--dry-run]` | Skills inutilisées : signalées à 14 jours, archivées à 30 ; jamais celles qui sont épinglées, ni celles venues avec un projet (signalées seulement). Propose aussi de resserrer la portée d'une skill, sans rien déplacer |
| `dotfiles brain compile [<casquette>] [--repo CHEMIN]` | Compile `MEMOIRE.md` et `INDEX.md` par casquette, budget de 4 000 caractères ([détails](brain.md#mémoire-chaude-ménage-et-contrôles)) |
| `dotfiles brain lint [--json] [--repo CHEMIN]` | Ménage : budget, doublons, contradictions, faits dépassés, liens cassés, skills proches, secrets ; code 1 s'il y a une erreur |
| `dotfiles brain check [--staged]` | Secrets, injections et Unicode invisible (appelé par le hook de pré-commit du dépôt de contexte) |

**Skills** (portées : `commun`, une casquette, `projet:<nom>`) :

| Commande | Rôle |
|---|---|
| `dotfiles brain skills list [--json]` | Skills du dépôt : portée, origine, usage sur 30 jours, état (à surveiller, à archiver, épinglée), archivées comprises |
| `dotfiles brain skills list --ici` · `--projet <nom> [--casquette <c>]` | Ce que dotfiles pose pour un projet : commun, la casquette du projet et ses skills ; à nom égal, le plus précis l'emporte (le « masque » est indiqué). `--ici` ajoute les skills non gérées du dossier et dit lesquelles masquent une skill du dépôt ou ne sont pas encore suivies |
| `dotfiles brain skills lint [--json]` | Contrôle en lecture seule : doublon de nom entre portées, dossier de casquette inconnue, lien posé par brain cassé, skill non gérée qui masque une skill du dépôt. Code de sortie 1 s'il y a un constat |
| `dotfiles brain skills adopt [<nom> --vers <portée> [--relu]]` | Sans nom : liste les skills non gérées (`~/.claude/skills`, `.agents/skills`, `.opencode/skills`, celles du dépôt courant) et, en terminal, propose de copier chacune. Avec : la copie dans la portée choisie. Jamais automatique, rien n'est déplacé ; contrôles de contenu, `--relu` obligatoire si elle contient du code ([Sécurité](securite.md#skills--du-code-que-lagent-exécute)) |
| `dotfiles brain skills add <nom> --description "…" [--casquette X \| --projet Y]` | Crée la skill (commun par défaut), contrôle secrets et consignes cachées, un commit |
| `dotfiles brain skills move <nom> --vers commun\|<casquette>\|projet:<nom> [--de <portée>]` | Déplace une skill d'une portée à l'autre (jamais une copie) |
| `dotfiles brain skills archive <nom> [--de <portée>]` | Range la skill dans `archives/skills/<portée>/` (`projet-<projet>` pour une skill de projet) ; refusée si elle est épinglée |
| `dotfiles brain skills rm <nom \| portée/dossier> [--de <portée>] [--confirme <nom>]` | Supprime une skill, active ou archivée, après confirmation du nom ; l'historique git la garde |
| `dotfiles brain skills apply` · `skills clean` | Pose (à chaque début de session) ou retire les liens des skills effectives du dossier, sans rien écraser ni versionner |
| `dotfiles brain skills migrate [--yes]` | Range un ancien dépôt à plat par portée, en un commit |
| `dotfiles brain skills update [--yes]` | Compare tes skills à celles du modèle livré avec dotfiles et les remplace à ta demande |

### Cockpit (module cockpit)

Interface locale ([Cockpit](cockpit.md)).

| Commande | Rôle |
|---|---|
| `dotfiles cockpit [écran] [--port N] [--no-open]` | Sert le cockpit sur `127.0.0.1` (port 8731 par défaut) et ouvre le navigateur ; Ctrl-C l'arrête. `écran` ouvre directement `relire`, `memoire`, `skills`, `connecteurs` ou `casquettes`. Avec le module, `brain status`, `dotfiles status` et la barre des menus renvoient les propositions à relire vers `dotfiles cockpit relire` (contrôles et lint compris) plutôt que vers GitHub ou `brain merge` |
| `dotfiles set cockpit port <N>` | Port du cockpit, propre à ce Mac (1 024 à 65 535) |

### Casquettes (module brain)

Une casquette (pro, perso…) regroupe des comptes ; elle est active dans les dossiers de ses comptes git, et ses jetons ont leur propre trousseau ([détails](brain.md#casquettes--un-trousseau-par-rôle)). Chaque commande modifie `casquettes.toml` dans ton dépôt de contexte, fait un commit et le pousse : tes autres Macs le reçoivent à leur synchronisation suivante.

| Commande | Rôle |
|---|---|
| `dotfiles casquette list [--json]` | Casquettes, leurs comptes (signale ceux absents de ce Mac), comptes de `commun`, casquette du dossier courant, trousseaux manquants |
| `dotfiles casquette add <nom>` · `casquette remove <nom>` | Ajoute ou retire une casquette ; `remove` refuse une casquette qui cite encore des comptes (ils passeraient à `commun`) |
| `dotfiles casquette quitter <nom>` | Quitter une casquette (départ d'une entreprise), élément par élément et avec accord : révocation des jetons (API GitLab, sinon le lien), comptes et clés de signature, trousseau, contenu du dépôt de contexte (archivé, retiré ou gardé), puis la casquette. Rien ne passe à `commun` ([ADR 0011](adr/0011-quitter-une-casquette.md)) |
| `dotfiles set account <compte> casquette <nom>` | Rattache ou déplace un compte ; `""` le rend à `commun`. Son jeton reste où il est jusqu'à `secret migrate` |
| `dotfiles set casquette <nom> passerelle <compte>` | Compte LiteLLM ou Bedrock des agents de cette casquette (`""` = retirer) |
| `dotfiles set casquette <nom> usage sans-projet\|complet` | `sans-projet` : l'usage des skills de cette casquette ne note plus le nom du projet dans `.usage/` (partagé entre tes Macs) ; le curateur ne propose alors plus de ranger une skill dans un projet. `complet` (par défaut) le note |
| `dotfiles set casquette <nom> symbole <s>` · `set casquette <nom> couleur <c>` | Son apparence au cockpit, dans l'invite et la barre des menus. Donnée à la création (le premier couple libre de la palette) ; symboles ■ ● ▲ ★ ⬟ ✚ ▼ ✦ ⬢ ◐ ❖ ✱ ◼ ⬣ ✸ (jamais celui d'une autre casquette), couleurs bleu, violet, cyan-vif, laiton, bleu-vif, violet-vif, cyan. ◆ reste à `commun` |

### Langages (via mise)

| Commande | Rôle |
|---|---|
| `dotfiles runtime add [<langage>] [--no-apply]` | Ajoute un langage : `node`, `yarn`, `pnpm`, `python`, `uv`, `rust` ou `bun`. Sans nom : un menu des langages pas encore configurés. Pose la question de la version (une valeur est suggérée : `lts`, `3.13`, `stable`, `latest`…) ; yarn et pnpm la laissent facultative |
| `dotfiles runtime list` | Langages configurés : version par défaut et version(s) réellement installée(s) |
| `dotfiles runtime remove <langage>` | Retire un langage (les versions installées restent : `mise prune` pour le ménage) |

- **Prérequis** : yarn et pnpm demandent Node. Si un langage nécessaire manque, `runtime add` et `app add --npm|--pipx|--cargo` te proposent de l'ajouter ; sans terminal, un avertissement seulement.
- **Versions par projet** : la version choisie ici est le repli. Dans un projet, mise lit en priorité son `mise.toml` ou `.tool-versions` (le fichier le plus proche l'emporte, outil par outil, après `mise trust`), et les fichiers de version habituels : `.nvmrc` et `.node-version` pour Node, `packageManager` pour yarn, pnpm et bun, `.python-version` pour Python, `.bun-version` pour bun, `rust-toolchain.toml` pour Rust. uv n'a pas de fichier de version propre : utilise `mise.toml`.
- Si l'outil est déjà installé par Homebrew, celui de mise passe devant ; Homebrew n'est pas touché.
- Ajouter un langage à dotfiles : une ligne dans la table `DOTFILES_RUNTIMES` de `home/dot_local/lib/dotfiles/common.sh`.

### Réglages

Une valeur vide (`""`) retire le champ.

| Commande | Champs |
|---|---|
| `dotfiles set account <nom> <champ> <valeur>` | `host`, `login`, `email`, `fullname` (git ; le jeton des agents : `dotfiles account agent`) ; `url`, `models`, `model`, `context` (LiteLLM : taille de contexte en tokens, déclarée telle quelle à opencode ; utile pour un modèle local) ; `region` (Bedrock) |
| `dotfiles set tool <outil> <champ> <valeur>` | `model`, `models` (liste séparée par des virgules ; sur LiteLLM ils s'écrivent sur le compte), `region`, `profile` (`standard`, `econome`). Pour opencode seulement : `small_model`, `input_limit`, `cache` |

Tout se règle aussi à la main : `chezmoi edit-config`, puis `chezmoi apply`.

### Divers

| Commande | Rôle |
|---|---|
| `dotfiles doctor` | **Vérifie dotfiles lui-même** (après une installation, une mise à jour, ou quand quelque chose ne marche pas) ; ne répète pas `status`, qui garde les expirations et les mises à jour de paquets. Signale un outil plus ancien que ce que dotfiles demande, avec la raison et la commande (opencode 2.2.3 pour les garde-fous globaux, Claude Code 1.0.62 pour le hook de début de session ; table `DOTFILES_MIN_VERSIONS` de `common.sh`). Vérifie l'installation (dont l'expiration réelle des jetons GitHub et GitLab, qui corrige une date notée à la main, et leurs droits trop larges ; les fichiers de dotfiles modifiés hors du dépôt, les dépôts où un `core.hooksPath` local désactive gitleaks et les comptes git sans compte agent) et teste chaque jeton auprès de son service |
| `dotfiles doctor --rapport` | Diagnostic à coller dans une issue ou à envoyer à un collègue : versions (dotfiles, macOS, outils), modules, nombre de comptes par type, puis la sortie de `doctor`. Noms de comptes, logins, emails, noms, hôtes internes, casquettes et chemin personnel sont masqués ; si un texte ressemble à un jeton, rien n'est affiché. Copier : `dotfiles doctor --rapport \| pbcopy` |
| `dotfiles ici [--json] [--check]` | Tout ce qui s'applique au dossier courant, en lecture seule : casquette (symbole et couleur), état de son trousseau (jamais lu), compte git, identité et signature, jeton des agents (réduit ou complet), compte IA, connecteurs de la casquette, jetons fournis aux commandes, langages (mise), fiche du projet (module brain). `--check` : code 2 si quelque chose est à regarder (trousseau verrouillé, agents sur le jeton complet) |
| `dotfiles which [--type T] [--host H] [--caller]` | Compte utilisé dans le dossier courant. `--caller` : celui de l'appelant (`<compte>--agent` si la commande vient d'un agent IA et que le compte a un jeton pour ses agents) |
| `dotfiles audit` | Jetons expirés ou bientôt expirés (identique à `secret audit`) |
| `dotfiles token renew <compte> [--expires AAAA-MM-JJ]` | Renouvelle le jeton d'un compte GitHub ou GitLab (`<compte>--agent` : celui de ses agents). **GitLab** : rotation par l'API (le jeton doit avoir le droit `api` ou `self_rotate`), nouveau jeton aux mêmes droits rangé directement au trousseau, jamais affiché, l'ancien révoqué aussitôt (échéance : 90 jours, ou `--expires`). **GitHub fine-grained** : la page de création arrive pré-remplie (nom, propriétaire, durée : 90 jours ou celle de `--expires`, 366 au plus, droits `contents`, `pull_requests`, `issues` en écriture) ; seuls les dépôts restent à choisir. **GitHub classique**, ou GitLab sans ce droit : la page de création s'ouvre pré-remplie (mêmes droits ; `self_rotate` proposé pour GitLab), saisie masquée, test, puis le lien pour révoquer l'ancien ; avec `--expires`, GitHub classique ne pré-remplit pas la date : la commande te dit laquelle choisir. Aussi depuis la ligne « expire bientôt » de la barre des menus |
| `dotfiles incident [<compte>…]` | Un jeton a peut-être fuité : verrouille tous les trousseaux, montre qui a lu chaque jeton (7 jours) et où le révoquer, puis révoque et remplace un par un avec ton accord (GitLab : rotation par l'API ; GitHub : guidé ; autres : lien et saisie), et reverrouille. Sans compte : tous, jetons des agents compris ([En cas de fuite](incident.md)) |
| `dotfiles bench [--detail]` | Temps de démarrage du shell, jusqu'au premier prompt (invite et plugins de saisie compris), et ce que notre config y ajoute, découpé : démarrage, invite starship dans le dossier courant, plugins de saisie ; `--detail` : les fonctions les plus coûteuses au démarrage et au chargement des plugins (zprof) ; `DOTFILES_BENCH_RUNS` : nombre de lancements par mesure (10) ([Lenteur du shell](depannage.md#lenteur-du-shell)) |
| `dotfiles regen` | Régénère la config sans passer par chezmoi |
| `dotfiles version` | Version installée (commit du dépôt au dernier `chezmoi apply`) ; `doctor` signale si le dépôt est plus récent (→ `dotfiles update`) ; installé par Homebrew : le numéro de la version (`VERSION`) |


## Réglages macOS

Les réglages du Mac se déclarent comme les outils ([ADR 0013](adr/0013-reglages-macos-declares.md)) : la valeur voulue est dans ta config, `dotfiles status` montre l'écart, `dotfiles clean` propose de remettre la valeur voulue ou d'adopter l'actuelle, et l'export les emporte (l'import les réapplique).

| Commande | Effet |
|---|---|
| `dotfiles pref list` | Le catalogue : Dock (taille, masquer, apps récentes, position), bureaux, Finder (extensions, fichiers cachés, barres), clavier (répétition, délai, accents), captures d'écran (dossier, format, ombre), habillage du Terminal (`terminal.habillage` : clair, sombre, auto ou non ; profils « dotfiles clair » et « dotfiles sombre » aux 16 couleurs de la charte, importés puis choisis par défaut ; auto suit l'apparence de macOS, et un changement d'apparence apparaît comme un écart que `clean` ou `pref sync` corrige). Pour chacun : valeur voulue, valeur actuelle, ✓ ou ⚠ |
| `dotfiles pref add <réglage> <valeur>` | Déclare le réglage et l'applique (`defaults write`, puis Dock, Finder ou SystemUIServer relancé). Oui/non pour un réglage oui-non (`dotfiles pref add dock.masquer oui`), un nombre ou un texte sinon (`dotfiles pref add captures.dossier ~/Captures`) |
| `dotfiles pref remove <réglage>` | Ne plus le déclarer ; sa valeur actuelle reste sur le Mac |
| `dotfiles pref sync` | Réapplique les réglages déclarés qui diffèrent (aussi fait par `dotfiles import`) |

## `secret`

Les jetons vivent dans le trousseau macOS `work-secrets` ; avec le module brain et des casquettes, dans un trousseau par casquette (`secrets-pro`, `secrets-perso`…) et `secrets-commun`. **Ne mets jamais un jeton dans la commande** : il est demandé à une invite masquée.

| Commande | Rôle |
|---|---|
| `secret set <nom> [--expires AAAA-MM-JJ] [--confirm\|--no-confirm]` | Enregistre ou remplace un jeton. `--confirm` : macOS demande une confirmation à chaque lecture (jetons sensibles) ; `--no-confirm` : retour à la lecture sans invite ; sans option, le mode actuel est conservé. `secret list` indique les jetons en mode confirmation. Pour un compte GitHub ou GitLab, l'expiration est **lue chez l'hébergeur** (plus de question ; elle l'emporte sur `--expires`) et ses droits sont affichés, avec un avertissement s'ils dépassent ce dont git a besoin |
| `secret timeout [<minutes>]` | Montre ou règle le délai de verrouillage automatique des trousseaux dotfiles (15 min par défaut ; 1 à 1440). Les trousseaux déjà créés gardent leur ancien délai (1 h) jusqu'à `secret timeout 15` |
| `secret list` | Jetons et dates d'expiration |
| `secret audit [--days N]` | Jetons expirés ou expirant sous N jours (14 par défaut) |
| `secret journal [--jour\|--semaine\|--mois\|--brut]` | Qui a fait lire quel jeton : lectures par les assistants de dotfiles (git, docker, `gh`/`glab`, serveurs MCP, clé IA), groupées par appelant (toi, `claude`, `opencode`…) et par jeton, avec l'usage ; jamais la valeur. `--brut` : les 50 dernières lignes. Gardé 30 jours dans `~/.local/state/dotfiles/acces.log` (`DOTFILES_NO_ACCESS_LOG=1` : rien n'est noté) |
| `secret locked <nom>` | Code de sortie seulement : 0 si le trousseau de ce secret est verrouillé, 1 s'il est ouvert, 2 si l'état est inconnu. N'affiche jamais d'invite (pour les scripts et la barre des menus) |
| `secret unlock [<casquette>]` · `secret lock [<casquette>]` | Déverrouille / verrouille le trousseau (il se verrouille seul après 15 min d'inactivité — `secret timeout` — et à la mise en veille). Avec des casquettes : `unlock` seul ouvre celui de la casquette du dossier courant et `commun`, jamais les autres ; `lock` seul les ferme tous |
| `secret confirm <nom> on\|off` | Active ou retire la confirmation à chaque lecture d'un jeton déjà enregistré, **sans le ressaisir** : il est relu puis réécrit dans le nouveau mode. Si la réécriture échoue, l'ancienne entrée est remise ; la date d'expiration est gardée |
| `secret get <nom>` | Affiche un jeton (pour les scripts) |
| `secret rm <nom>` | Supprime un jeton |
| `secret init [<casquette>]` | Crée le trousseau s'il n'existe pas (fait par l'installation) ; avec des casquettes, ceux qui manquent (un par casquette, et `commun`) |
| `secret migrate` | Range chaque secret dans le trousseau de sa casquette : depuis `work-secrets`, ou après un changement de casquette. Demande la casquette des secrets qui n'en ont pas d'évidente ; rien ne bouge sans ton accord |
| `secret migrate --back` | Remet tous les secrets dans `work-secrets` (à faire avant de retirer le module brain) |

Avec des casquettes, un nom de secret peut être préfixé : `secret set perso/notion`, `dotfiles-secret-exec NOTION=perso/notion -- …`. Sans préfixe, le trousseau est celui de la casquette du compte (ou de `mcp-<casquette>-…`, ou d'un compte `commun`), sinon celui de la casquette du dossier courant, puis `commun`. `work-secrets` reste lu en dernier tant que la migration n'est pas faite.

## Utiliser dotfiles dans un script

- **JSON** (jamais de jeton ni de valeur de secret) : `dotfiles status --json`, `dotfiles account list --json`, `secret list --json`, `dotfiles app list --json`, `dotfiles ia --json`, `dotfiles doctor --json` (`{ok, points, warnings}`).
- **Codes de sortie** : `0` réussi ; `1` erreur (commande refusée, usage, échec). Avec `--check`, `dotfiles status` et `dotfiles doctor` rendent `2` s'il y a des points à regarder ou à traiter, `0` sinon ; sans `--check`, ils rendent `0` dès qu'ils ont pu s'exécuter, comme avant. Exemple : `dotfiles doctor --check --json > rapport.json || echo "à regarder"`.
- **Sans question** : `-y` / `--yes` pour `update`, `update --revenir`, `move`, `app adopt`, `mcp adopt`, `tool add` (installation par Homebrew) et `import`. Les gestes destructifs gardent leur confirmation : `account remove`, `casquette quitter`, les suppressions de `clean`, la suppression d'une clé de signature.
- **Hors terminal**, une commande à qui il manque un argument affiche son usage (code 1) au lieu de proposer une liste ; les couleurs sont coupées (aussi avec `NO_COLOR` ou `DOTFILES_COLOR=never`).
