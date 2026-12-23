# dotfiles

[![CI](https://github.com/datichb/dotfiles-publication/actions/workflows/ci.yml/badge.svg)](https://github.com/datichb/dotfiles-publication/actions/workflows/ci.yml) · [Doc en ligne](https://dotfiles.datiche.fr/) · [Code](https://github.com/datichb/dotfiles-publication)

Ton Mac prêt pour le travail en une commande.

- **Le bon compte git, automatiquement** : selon le dossier où tu travailles, git utilise le bon compte (GitHub, GitLab), le bon nom et le bon email. Fini le commit pro signé avec ton email perso. Et si tu veux, tes commits sont signés (« Verified ») avec une clé par compte : `dotfiles sign on <compte>`.
- **Des jetons en sécurité** : rangés dans un trousseau macOS dédié, jamais dans un fichier. Le terminal te prévient 14 jours avant leur expiration.
- **Les outils IA prêts à l'emploi** : Claude Code et opencode branchés sur une passerelle LiteLLM (celle de ton entreprise, par exemple), sur Bedrock ou sur un modèle local, avec tes serveurs MCP et les mêmes garde-fous pour les deux. Les agents peuvent recevoir leur propre jeton git, à droits réduits.
- **Tes outils sous contrôle** : ce que tu installes rejoint ton catalogue, et le retirer emporte ses dépendances devenues inutiles.
- **L'état du Mac d'un coup d'œil** : dans le terminal (`dotfiles status`) ou dans la barre des menus (`dotfiles menubar on`).
- **Node, yarn et pnpm** à la bonne version pour chaque projet.
- **Un terminal rapide et protégé** : les secrets sont bloqués dans les commits (y compris dans les projets qui ont leurs propres hooks, husky) et exclus de l'historique.
- **Plusieurs Macs alignés** : un export (chiffré si tu veux) pour réinstaller, et `dotfiles compare` pour voir ce qui diffère d'un Mac à l'autre. Tes réglages macOS (Dock, Finder, clavier…) se déclarent aussi.

Rien de personnel n'est versionné : tes comptes, ta config Claude Code et tes jetons restent sur ton Mac, et un export te permet de tout retrouver sur un nouveau Mac.

## Démarrer

### 1. Prérequis

- macOS avec [Homebrew](https://brew.sh).
- Rien à demander pour le code : il est public, sur [datichb/dotfiles-publication](https://github.com/datichb/dotfiles-publication), une version par date ([toutes les nouveautés](NOUVEAUTES.md)).
- Tes jetons, **chacun avec une date d'expiration** :

| Pour | Où le créer | Droits à cocher |
|---|---|---|
| GitHub | [Jeton **fine-grained**](https://github.com/settings/personal-access-tokens) | Contents : *Read and write* · Pull requests : *Read and write* si tu utilises `gh` |
| GitLab | `https://<ton-gitlab>/-/user_settings/personal_access_tokens`, jeton **classique** | `read_repository`, `write_repository`, plus `api` si tu utilises `glab` |
| LiteLLM | Ta clé personnelle sur la passerelle | — |
| Images Docker privées (ghcr.io) | [Jeton **classic**](https://github.com/settings/tokens/new?scopes=read:packages&description=dotfiles-ghcr) : les jetons fine-grained ne marchent pas pour les paquets | `read:packages` seulement |

> Les jetons GitLab « fine-grained » sont en bêta. Avec eux, git peut échouer (403) : préfère un jeton classique.

### 2. Récupérer dotfiles

**Par Homebrew (le plus simple)** : chaque version est vérifiée par son empreinte, et `dotfiles update` passe ensuite par `brew upgrade`.

```bash
brew install datichb/tap/dotfiles
```

**Ou en clonant le dépôt**, si tu veux modifier dotfiles ou y contribuer. Le nom du dossier indique à git quel compte utiliser : un dépôt cloné dans `~/workspace/github-perso/` utilise ton compte GitHub perso. Range donc ce dépôt **dans le dossier d'un de tes comptes**, et ne le déplace plus après l'installation.

```bash
mkdir -p ~/workspace/<nom-du-compte>          # ex. ~/workspace/github-perso
cd ~/workspace/<nom-du-compte>
git clone https://github.com/datichb/dotfiles-publication dotfiles   # public : aucun identifiant demandé
cd dotfiles
```

> Depuis une copie privée de ce dépôt (celle de ton équipe, par exemple), git demande un identifiant : colle ton jeton comme mot de passe. Pendant l'installation, donne au compte de ce dossier **exactement le même nom** que le dossier (le script propose `gitlab-<login>` ou `github-<login>`).

### 3. Installer

> ⚠️ **Le jeton se colle à l'invite masquée, jamais dans la commande** : sinon, il finit dans l'historique du terminal.

```bash
"$(brew --prefix)/opt/dotfiles/libexec/install.sh"   # installé par Homebrew
./install.sh                                         # depuis ton clone
```

Le script installe le socle d'outils (`home/dot_config/dotfiles/Brewfile.socle`), sauvegarde tes anciens fichiers de config dans `~/.dotfiles-backup/`, déploie les nouveaux, puis te pose des questions :

1. **Dossier de travail** : `~/workspace` par défaut.
2. **Mot de passe du trousseau `work-secrets`** : choisis-en un dédié, tu le retaperas pour déverrouiller tes jetons.
3. **Comptes**, en boucle : type, hôte, login (ton **identifiant**, pas ton email), nom et email des commits, jeton, puis expiration.
4. **Node** (puis yarn, pnpm), **Claude Code** et **opencode**.

Tout ce que tu sautes s'ajoute plus tard (`dotfiles account add`, `dotfiles runtime add …`, `dotfiles tool add …`). Le script peut être relancé sans risque.

### 4. Vérifier

Ferme le Terminal (Cmd + Q), rouvre-le, puis :

```bash
dotfiles doctor      # chaque jeton doit être « accepté » (ou « reconnu »)
```

Un souci ? Voir [Dépannage](docs/depannage.md).

---

## Je veux…

| Je veux… | Section | Plus de détails |
|---|---|---|
| Que git, `gh`, `glab` et docker utilisent le bon compte selon le dossier | [Comptes par dossier](#comptes-par-dossier) | [Commandes](docs/commandes.md#comptes) |
| Ranger mes jetons en sécurité et savoir quand ils expirent | [Jetons et trousseau](#jetons-et-trousseau) | [Sécurité](docs/securite.md) |
| Réagir si un jeton a fuité | `dotfiles incident` | [En cas de fuite](docs/incident.md) |
| Savoir ce qui s'applique dans ce dossier (compte, casquette, passerelle IA) | `dotfiles ici` | [Commandes](docs/commandes.md#divers) |
| Signer mes commits (« Verified ») | [Commits signés](#commits-signés) | [Commandes](docs/commandes.md#commits-signés) |
| Brancher Claude Code et opencode sur une passerelle LiteLLM | [Outils IA](#outils-ia) | [Outils IA](docs/outils-ia.md) |
| Utiliser Bedrock ou un modèle local (LM Studio, Ollama) | [Outils IA](#outils-ia) | [Outils IA](docs/outils-ia.md#bedrock) |
| Donner aux agents IA un jeton git réduit | [Jeton des agents](#jeton-des-agents) | [Sécurité](docs/securite.md#agents-ia) |
| Partager mes serveurs MCP entre les deux outils | [Serveurs MCP](#serveurs-mcp) | [Outils IA](docs/outils-ia.md#serveurs-mcp) |
| Installer et retirer des outils proprement | [Catalogue d'outils](#catalogue-doutils) | [Commandes](docs/commandes.md#catalogue-doutils-homebrew) |
| Choisir la version de Node, yarn ou pnpm par projet | [Langages](#langages) | [Commandes](docs/commandes.md#langages-via-mise) |
| Voir ce qui s'écarte de ma config | [État du Mac](#état-du-mac) | [Commandes](docs/commandes.md#état-du-mac) |
| Activer les hooks d'un projet (husky) sans perdre gitleaks | [Hooks des projets](#hooks-des-projets) | [Dépannage](docs/depannage.md#hooks-git--gitleaks-ne-tourne-pas-dans-un-dépôt) |
| Déclarer mes réglages macOS (Dock, Finder, clavier, Terminal) | [Réglages macOS](#réglages-macos) | [Commandes](docs/commandes.md#réglages-macos) |
| Séparer mon travail pro et perso | [Casquettes](#casquettes) | [Brain](docs/brain.md#casquettes--un-trousseau-par-rôle) |
| Avoir les mêmes instructions, mémoire et skills partout | [Brain](#brain--le-dépôt-de-contexte) | [Brain](docs/brain.md) |
| Relire ce que l'agent propose de retenir | [Cockpit](#cockpit) | [Cockpit](docs/cockpit.md) |
| Retrouver mon Mac après un formatage | [Réinstaller ton Mac](#réinstaller-ton-mac) | [Commandes](docs/commandes.md#réinstallation) |
| Garder plusieurs Macs alignés | [Plusieurs Macs](#plusieurs-macs) | [Brain](docs/brain.md#plusieurs-macs) |
| Savoir ce qui a changé après une mise à jour | [Mettre à jour](#mettre-à-jour) | [Nouveautés](NOUVEAUTES.md) |
| Retirer dotfiles, ou quitter une casquette (départ d'une entreprise) | `dotfiles uninstall` | [Quitter dotfiles](docs/quitter.md) |

---

## Fonctionnalités

Chaque section dit à quoi ça sert et comment l'activer. Toutes les commandes : [Toutes les commandes](docs/commandes.md).

### Comptes par dossier

Le nom du dossier choisit le compte : `~/workspace/gitlab-pro/` utilise ton compte GitLab pro, `~/workspace/github-perso/` ton compte GitHub perso. `dotfiles clone <adresse>` range le dépôt dans le bon dossier pour toi, et `dotfiles move <dossier> <compte>` rattrape un dépôt mal placé. `git` (`clone`, `pull`, `push`), `gh`, `glab` et `docker pull ghcr.io/…` prennent le compte du dossier, sans rien te demander. Hors de ces dossiers, git refuse de commiter : pas d'email pro dans un dépôt perso.

```bash
dotfiles account add      # ajoute un compte (github, gitlab, ghcr, service, litellm, bedrock)
dotfiles account list     # tes comptes et l'expiration de leur jeton
dotfiles which            # compte utilisé dans le dossier courant
dotfiles ici              # tout ce qui s'applique ici : compte, casquette, passerelle IA, jeton des agents
dotfiles doctor           # le premier réflexe quand quelque chose ne marche pas
```

### Jetons et trousseau

Les jetons sont rangés dans un trousseau macOS dédié, jamais dans un fichier. Le terminal te prévient 14 jours avant leur expiration. Le trousseau se verrouille seul après 15 minutes d'inactivité.

```bash
secret set <nom>       # enregistre ou renouvelle un jeton (à l'invite masquée)
secret list            # tes jetons et leurs dates d'expiration
secret unlock          # déverrouille le trousseau
secret journal         # qui a lu quel jeton (toi, Claude Code, opencode…), jamais la valeur
```

Renouveler un jeton : voir [ci-dessous](#renouveler-un-jeton).

### Commits signés

Chaque compte git peut signer ses commits avec sa propre clé SSH : ils apparaissent « Verified » chez GitHub ou GitLab.

```bash
dotfiles sign on <compte>    # crée la clé, active la signature, affiche la clé publique à déclarer
dotfiles sign list           # comptes, signature activée ou non
```

Déclare ensuite la clé comme clé de **signature** chez l'hébergeur ([détails](docs/commandes.md#commits-signés)).

### Outils IA

Claude Code et opencode passent par ta passerelle LiteLLM, avec les mêmes garde-fous.

```bash
dotfiles account add --type litellm   # adresse de la passerelle (sans /v1) et ta clé
dotfiles tool add claude-code         # ou opencode
dotfiles models                       # modèles proposés par la passerelle
```

Ensuite, lance `claude` ou `opencode` dans ton projet. Bedrock (`--type bedrock`) et un modèle local sur ton Mac (LM Studio, Ollama : un compte `litellm` à l'adresse `http://127.0.0.1:…`, sans clé) se branchent de la même façon. Réglages, coûts, cache : [Outils IA](docs/outils-ia.md).

### Jeton des agents

Un agent IA (Claude Code, opencode, Gemini CLI, Cursor…) peut recevoir son propre jeton git, à droits réduits (dépôts choisis, lecture seule…) : rattaché au compte, sans second compte ni dossier. Quand la commande vient d'un agent, git, `gh` et `glab` utilisent ce jeton, jamais le tien.

```bash
dotfiles account agent gitlab-pro   # crée le jeton réduit chez l'hébergeur, puis colle-le ici
dotfiles account list               # sa ligne « ↳ agents », avec son expiration
```

[Détails et limites](docs/securite.md#agents-ia).

### Serveurs MCP

Une seule liste de serveurs pour Claude Code et opencode, jetons au trousseau.

```bash
dotfiles mcp adopt     # reprend ce que tu as configuré à la main (jetons en clair → trousseau)
dotfiles mcp list      # serveurs, outils et état de leurs jetons
```

Ajouter un serveur : `dotfiles mcp add` ([exemples](docs/outils-ia.md#déclarer-un-serveur)).

### Catalogue d'outils

Ce que tu installes passe par un catalogue : retirer un outil emporte ses dépendances devenues inutiles.

```bash
dotfiles app add <nom>     # installe et ajoute au catalogue
dotfiles app adopt         # rattrape ce que tu as installé avec `brew install`
dotfiles app remove <nom>  # désinstalle et propose de retirer les dépendances inutiles
```

### Hooks des projets

gitleaks bloque les secrets dans tous tes commits. Un projet qui a ses propres hooks (husky) les garde : dotfiles relance gitleaks avant eux. Si ses hooks n'ont jamais été activés sur ce Mac (`npm install` fait dans un conteneur, par exemple) :

```bash
dotfiles hooks                      # les dépôts qui ont leurs propres hooks, et leur état
dotfiles hooks activer <dossier>    # active husky pour ce projet seulement, sans rien changer à ce qu'il versionne
```

### Langages

Node, yarn et pnpm (via [mise](https://mise.jdx.dev)) à la bonne version pour chaque projet.

```bash
dotfiles runtime add node      # ou yarn, pnpm, python, uv, rust, bun
```

- **Node** : une version par défaut (LTS proposée). Un projet peut imposer la sienne avec `mise.toml`, `.nvmrc` ou `.node-version`.
- **yarn / pnpm** : la version vient du champ `packageManager` du `package.json`. Sans ce champ, fixe-la pour **un dossier entier**, sans rien ajouter aux dépôts :
  ```bash
  cd ~/workspace/gitlab-pro && mise use --path mise.toml yarn@4.14.1 && mise trust
  ```
- La première fois que tu entres dans un projet, mise demande `mise trust` : lis sa config avant d'accepter ([Sécurité](docs/securite.md)).

### État du Mac

```bash
dotfiles status        # ce qui s'écarte de ta config : outils hors catalogue, orphelins, jetons, espace récupérable
dotfiles clean         # fait le ménage, élément par élément et avec ton accord
dotfiles menubar on    # l'état dans la barre des menus, recalculé toutes les heures
```

### Réglages macOS

Tes réglages du Dock, du Finder, du clavier, des captures d'écran et du Terminal se déclarent : ils sont réappliqués sur un nouveau Mac et `status` signale ceux qui s'écartent.

```bash
dotfiles pref list                       # le catalogue des réglages, et leur valeur ici
dotfiles pref add dock.masquer oui       # déclare et applique
dotfiles pref add terminal.habillage auto   # les couleurs de dotfiles dans le Terminal, clair ou sombre selon macOS
```

### Casquettes

Une casquette (pro, perso…) regroupe des comptes. Elle a son trousseau, sa passerelle IA et ses connecteurs : une session pro ne lit pas les jetons du perso. Module `brain` requis.

```bash
dotfiles casquette add pro
dotfiles set account gitlab-pro casquette pro
dotfiles casquette list
```

[Détails](docs/brain.md#casquettes--un-trousseau-par-rôle).

### Brain : le dépôt de contexte

Facultatif : tes instructions, ta mémoire et tes skills d'agents IA dans un dépôt git, branché sur Claude Code et opencode. Créé en local pour toi, ou relié à ton dépôt privé pour être à jour sur tous tes Macs.

```bash
dotfiles module add brain                  # demande une adresse : vide = local seulement
dotfiles brain status                      # retard, conflits, liens, branches à relire
dotfiles brain skills list                 # tes skills par portée (commun, casquette, projet)
```

[Brain](docs/brain.md) : mémoire, fiches, skills, revue de fin de session.

### Cockpit

Facultatif (demande brain) : une interface locale pour relire ce que la revue propose de retenir, et gérer la mémoire, les skills, les casquettes et les connecteurs.

```bash
dotfiles module add cockpit
dotfiles cockpit
```

[Cockpit](docs/cockpit.md).

---

## Entretien

### Renouveler un jeton

Pour un compte GitHub ou GitLab : `dotfiles token renew <compte>` (ou la ligne « expire bientôt » de la barre des menus). Avec GitLab, si le jeton a le droit `self_rotate` (ou `api`), tout se fait sans navigateur : le nouveau jeton va directement au trousseau et l'ancien est révoqué. Sinon, la commande te guide pas à pas, comme ci-dessous.

Pour les autres comptes, à la main :

1. Crée le nouveau jeton, avec une date d'expiration.
2. Lance `secret set <nom-du-compte>`, **seul**, puis colle le jeton à l'invite et indique son expiration.
3. Lance `dotfiles doctor` : le compte doit afficher « jeton accepté ».
4. Révoque l'ancien jeton.

### Mettre à jour

```bash
dotfiles update
```

**Installé par Homebrew** : dotfiles te propose la nouvelle version du tap, l'installe après ton accord (`brew upgrade`, vérifiée par son empreinte), montre les nouveautés et ce qui va changer sur ton Mac, puis applique. **Installé en clonant le dépôt** : le dépôt est mis à jour (`git pull`), avec les mêmes étapes ; seuls les commits signés ou fusionnés par une pull request sont acceptés ([Sécurité](docs/securite.md#vérifier-ce-qui-arrive-par-dotfiles-update)). Dans les deux cas, rien n'est appliqué sans ton accord ([toutes les nouveautés](NOUVEAUTES.md)). Si quelque chose casse : `dotfiles update --revenir` réapplique la version d'avant. `dotfiles status` et la barre des menus te signalent quand une nouvelle version est disponible (pratique avec plusieurs Macs). Rouvre ensuite le Terminal. Un souci ? Voir [Dépannage](docs/depannage.md).

> **Installé en clonant le dépôt public** : `dotfiles update` refuse les nouvelles versions, signées par la clé du mainteneur et non par une clé de ton Mac. Passe plutôt à Homebrew avec `dotfiles update --vers-homebrew` (ton clone reste en place) ; sinon, lis ce qui change (les [nouveautés](NOUVEAUTES.md), ou `git log -p HEAD..origin/main` dans le dossier de dotfiles après un `git fetch`), puis `dotfiles update --no-verify`.

### Réinstaller ton Mac

Avant de formater :

```bash
dotfiles clean                      # fais le tri : ce qui n'est pas au catalogue ne sera pas réinstallé
dotfiles export ~/mon-mac.toml      # comptes, outils, serveurs MCP, catalogue, ta config Claude Code… sans aucun jeton
```

Range le fichier hors du Mac (NAS, clé, cloud). Sur le Mac neuf, avec Homebrew, récupère dotfiles comme à l'étape 2, puis :

```bash
"$(brew --prefix)/opt/dotfiles/libexec/install.sh" --from ~/mon-mac.toml   # installé par Homebrew
./install.sh --from ~/mon-mac.toml                                         # depuis ton clone
```

Tout est rejoué sans question ; seuls les jetons sont demandés, à l'invite masquée (Entrée seule pour les saisir plus tard avec `secret set`).

L'export ne contient aucun jeton, mais il décrit ton Mac (comptes, adresses). Pour le ranger dans un cloud : `dotfiles export --chiffre` (phrase de passe, avec age) ; `install.sh --from` et `dotfiles import` le déchiffrent. `status` te rappelle de refaire un export au bout de 30 jours.

### Plusieurs Macs

```bash
dotfiles compare ~/mon-mac.toml     # ce qui diffère entre ce Mac et un export
dotfiles compare <autre-mac> --aligner   # avec brain : compare à un autre Mac suivi, et ajoute ce qui manque ici
```

Avec le module brain et un dépôt distant, `dotfiles set brain machines on` fait suivre l'état de chaque Mac (sans compte ni jeton) : [Plusieurs Macs](docs/brain.md#plusieurs-macs).

---

## Pour aller plus loin

| Page | Contenu |
|---|---|
| [Toutes les commandes](docs/commandes.md) | Référence : comptes, catalogue, état du Mac, export, outils IA, MCP, modules, langages, réglages macOS, trousseau |
| [Nouveautés](NOUVEAUTES.md) | Ce qui a changé, jour par jour, écrit pour toi |
| [Outils IA](docs/outils-ia.md) | Passerelle LiteLLM, Bedrock, modèle local, modèles, coûts d'opencode, cache, serveurs MCP, garde-fous |
| [Brain](docs/brain.md) | Dépôt de contexte : mémoire, fiches, skills, revue, casquettes, connecteurs partagés |
| [Cockpit](docs/cockpit.md) | L'interface locale du dépôt de contexte |
| [Charte graphique](docs/charte-graphique.md) | Couleurs, thèmes clair et sombre, typographie, composants et règles de l'interface du cockpit |
| [Personnaliser](docs/personnaliser.md) | Alias, réglages git et zsh perso, config chezmoi |
| [Dépannage](docs/depannage.md) | Messages d'erreur courants, lenteur du shell |
| [Quitter dotfiles](docs/quitter.md) | `dotfiles uninstall` : ce qui part, ce qui reste |
| [Sécurité](docs/securite.md) | Où vivent les jetons, jeton des agents, garde-fous, limites connues |
| [En cas de fuite](docs/incident.md) | `dotfiles incident` : verrouiller, savoir qui a lu, révoquer et remplacer |
| [Contribuer](docs/contribuer.md) | Tests, règles, organisation du dépôt |
| [Décisions (ADR)](docs/adr/README.md) | Les choix techniques et leurs raisons, un fichier par décision |

## Licence

[MIT](LICENSE) : libre d'utiliser, de modifier et de redistribuer, en gardant la mention de droit d'auteur.
