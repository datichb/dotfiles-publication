# ADR 0004 — Casquettes, trousseau par casquette et connecteurs partagés

- Statut : accepté
- Date : 2026-12-10
- Issues : #62, #64
- Demande : [ADR 0003](0003-modules-brain-cockpit.md) (module brain)
- Complète : [ADR 0002](0002-config-agents-ia.md) (§ 2, serveurs MCP)
- Complétée par : [ADR 0007](0007-comptes-ia-par-casquette.md) (choix du compte IA par casquette, `passerelle`), [ADR 0011](0011-quitter-une-casquette.md) (quitter une casquette)

## Contexte

- Les comptes git sont déjà choisis selon le dossier de travail (`~/workspace/<compte>/`), et un même rôle (pro, perso) peut en compter plusieurs. Les agents IA, eux, voient partout les mêmes serveurs MCP, les mêmes règles et le même trousseau.
- Un seul trousseau (`work-secrets`) : tant qu'il est ouvert, un jeton perso est lisible pendant une session pro, et inversement.
- La liste des serveurs MCP (ADR 0002, `[[data.mcp]]`) est locale à chaque Mac. L'export la transporte vers un Mac neuf, mais deux ou trois Mac utilisés en parallèle divergent.
- Les connecteurs ne sont pas tous de même nature : certains ne tournent que sur le Mac, d'autres sont hébergés par l'utilisateur, d'autres encore sont branchés au compte de l'appli Claude (web, bureau, mobile).

Cette ADR ne s'applique que si le module brain est actif. Sans lui, rien ne change : un trousseau, une liste MCP locale.

## Décision

### 1. Une casquette regroupe des comptes, et s'active par leurs dossiers

Une casquette (le terme vient de la méthode CAPE) regroupe ce qui change d'un rôle à l'autre : comptes, passerelle IA, connecteurs, règles et ton, projets, et la part de mémoire et de skills qui s'y rapporte. Elle est déclarée dans le dépôt de contexte, sans aucun secret :

```toml
# <dépôt de contexte>/casquettes.toml
[pro]
comptes = ["gitlab-pro", "litellm"]    # noms de comptes dotfiles, de tout type
passerelle = "litellm"                 # celle des agents, si la casquette en a plusieurs
connecteurs = ["gitlab", "docs-pro"]

[perso]
comptes = ["github-perso", "github-asso"]
connecteurs = ["notion", "github"]
```

- **Une casquette liste des comptes, pas des dossiers.** Un compte git a déjà son dossier (`~/workspace/<compte>/`) : les dossiers d'une casquette sont ceux de ses comptes git. Une casquette peut avoir plusieurs comptes de chaque type (git, passerelle, ghcr, service…).
- **Un compte appartient à une seule casquette.** Un compte rattaché à aucune relève de `commun`.
- La casquette active est celle du compte du dossier courant (la même règle que pour git : le dossier le plus précis l'emporte). Hors de ces dossiers, seule `commun` s'applique.
- `passerelle` désigne le compte IA des agents de la casquette ; sans ce champ, le seul compte LiteLLM ou Bedrock de la casquette, s'il n'y en a qu'un.
- Faits et skills portent une étiquette `casquette:` (`pro`, `perso`, `commun`…). Une session ne charge que sa casquette et `commun` (ADR 0001 du dépôt de contexte).

**Tout se fait par des commandes** ; le fichier reste lisible et modifiable à la main :

```bash
dotfiles casquette list                          # casquettes, comptes, casquette du dossier courant
dotfiles casquette add <nom> · casquette remove <nom>
dotfiles account add … --casquette <nom>         # avec le module, account add pose aussi la question
dotfiles set account <compte> casquette <nom>    # rattacher ou déplacer un compte ("" = commun)
dotfiles set casquette <nom> passerelle <compte>
```

- Chaque commande écrit `casquettes.toml` dans le clone du dépôt de contexte, fait un commit direct (c'est l'utilisateur qui agit, pas une IA) et pousse. Les autres machines le reçoivent à leur synchronisation suivante.
- Les noms de comptes sont les mêmes d'une machine à l'autre (l'export les transporte). `dotfiles doctor` signale une casquette qui cite un compte absent de ce Mac, et un compte cité par deux casquettes.

### 2. Un trousseau par casquette

- Un trousseau macOS par casquette (`secrets-<casquette>`) et un `secrets-commun`, chacun avec son mot de passe et son délai de verrouillage.
- `secret` et `dotfiles-secret-exec` trouvent le trousseau par le préfixe du nom (`perso/notion`) ou, sans préfixe, par la casquette du dossier courant.
- À l'activation du module, une migration guidée répartit les secrets de `work-secrets` (rien n'est déplacé sans accord).
- `secret unlock [<casquette>]` déverrouille une casquette ; la barre des menus montre l'état de chaque trousseau.
- Le trousseau est propre à macOS : l'accès passe par une seule fonction de `common.sh`, pour qu'un équivalent Linux puisse s'y brancher.

### 3. Une liste de connecteurs commune, à trois portées

La déclaration vit dans le dépôt de contexte, au format de `[[data.mcp]]` (ADR 0002), avec deux champs de plus :

```toml
# <dépôt de contexte>/acces/connecteurs.toml
[[mcp]]
name = "notion"
url = "https://mcp.notion.example/mcp"
casquette = "perso"
portee = "compte"        # local | distant | compte
```

| Portée | Exemple | Ce que fait dotfiles |
|---|---|---|
| `local` | serveur lancé sur le Mac (`command`) | génère la config de Claude Code et d'opencode, avec le lanceur à jeton de l'ADR 0002 |
| `distant` | serveur hébergé par l'utilisateur, en HTTPS | idem, via `url` ; utilisable aussi depuis l'appli Claude s'il est joignable depuis internet (plus tard) |
| `compte` | connecteur branché au compte de l'appli Claude | rien n'est généré : la déclaration dit seulement qu'il devrait être connecté |

- Module brain actif : la liste du dépôt de contexte s'ajoute à la liste locale ; à nom égal, elle l'emporte.
- Les serveurs générés sont filtrés par la casquette du dossier courant (#64). Mécanisme retenu, après vérification dans les docs :
  - **Claude Code** : un fichier par casquette, passé à `--mcp-config` par la fonction `claude()` (sans `--strict-mcp-config` : les autres serveurs restent chargés).
  - **opencode** : la config globale est la même pour tous les dossiers (depuis l'[ADR 0007](0007-comptes-ia-par-casquette.md), `opencode` démarre en `--standalone`, mais ses connecteurs ne varient toujours pas par dossier). Un `opencode.json` de projet est posé à la racine du dossier de chaque compte git de la casquette ; il se fusionne avec la config globale.
  - Un connecteur dont la casquette n'est pas `commun` n'est jamais écrit dans la config globale des outils.
- Vérifier automatiquement les connecteurs `compte` réellement branchés dans l'appli est reporté.

### 4. Une déclaration partout, un secret par machine

- Un secret porte le même nom sur toutes les machines (`mcp-<casquette>-<connecteur>`, `mcp-commun-…` sans casquette), sa valeur est propre à chacune. Un connecteur partagé dont le secret ne suit pas ce nom est refusé.
- Un jeton différent par machine quand le service le permet : un Mac perdu se révoque seul.
- `dotfiles doctor` liste les connecteurs déclarés dont le secret manque sur ce Mac.
- Le dépôt de contexte peut contenir le **nom** d'un secret, jamais sa **valeur** (ADR 0001 du dépôt de contexte).

## Conséquences

- Une session pro ne voit ni les connecteurs, ni la mémoire, ni les jetons perso, tant que le trousseau perso est verrouillé.
- Un déverrouillage de plus par casquette utilisée.
- Ajouter un connecteur se fait une fois, pour tous les Mac ; seul le jeton est saisi sur chacun.
- `secret` et le lanceur MCP gagnent une résolution de trousseau : elle est testée dans `tests/run.sh`, avec et sans module brain.

## Alternatives écartées

- **Un seul trousseau, avec des préfixes** : pas d'isolation, tout est lisible dès qu'il est ouvert.
- **Synchroniser les secrets, chiffrés dans le dépôt de contexte** (age, sops) : refusé, la règle « aucun secret » y est stricte ; et une clé de déchiffrement commune ferait d'une machine perdue une fuite de tous les jetons.
- **Gérer les connecteurs dans chaque appli** : pas de partage entre machines, et rien pour les serveurs locaux.
- **Versionner la liste des connecteurs dans ce dépôt** : elle est personnelle.
