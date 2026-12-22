# ADR 0006 — Module brain : local d'abord, distant quand on veut

- Statut : accepté
- Date : 2026-12-11
- Complète : [ADR 0003](0003-modules-brain-cockpit.md) (§ 2 : le contenu vit dans un dépôt séparé) et [ADR 0004](0004-casquettes-et-acces.md)

## Contexte

Jusqu'ici, `dotfiles module add brain` exigeait l'adresse d'un dépôt git privé déjà structuré : sans lui, rien ne démarrait. Deux obstacles pour un nouvel utilisateur :

- il doit créer et structurer le dépôt à la main, sans gabarit ;
- il n'a pas toujours besoin du partage entre machines (un seul Mac, ou envie de commencer petit).

## Décision

### 1. Le dépôt distant est facultatif

Le dépôt de contexte est **toujours un dépôt git**, mais son remote est facultatif :

| Mode | Détection | Dossier | Synchronisation | Revue de session |
|---|---|---|---|---|
| **local** | aucun remote `origin` | `~/.local/share/dotfiles/context`, hors des dossiers de comptes | aucune (silencieuse, jamais une alerte) | branche locale `revue/<machine>/<date>`, à relire avec `dotfiles brain merge` |
| **distant** | un remote `origin` | `~/workspace/<compte>/<dépôt>` | pull au début de chaque session, push | branche poussée et pull request (inchangé) |

Le mode se lit dans le dépôt (présence d'un remote), pas dans un réglage : ajouter un remote à la main suffit à changer le comportement.

### 2. Un modèle de départ, livré avec dotfiles

`home/dot_local/lib/dotfiles/brain-template/` (déployé dans `~/.local/lib/dotfiles/`) contient le minimum fonctionnel : `AGENTS.md` guidé, `conventions.md`, `log.md` et les skills `ingest`, `lint` et `query`. `casquettes.toml` est généré avec une première casquette dont le nom est demandé ; `memoire/commun/`, `memoire/<casquette>/`, `inbox/` et `projets/` sont créés.

- Il est posé quand le dépôt est **vide** : dépôt local créé par `module add brain`, ou dépôt distant vide cloné. Jamais sur un dépôt qui a déjà du contenu, sauf `dotfiles brain scaffold` (ajoute seulement ce qui manque, sans écraser).
- Un dépôt distant **vide mais existant** reste un prérequis du mode distant : dotfiles ne crée pas de dépôt chez GitHub ou GitLab.

### 3. Les skills sont uniques, le personnel va dans `conventions.md`

Les trois skills sont identiques pour tout le monde. Ce qui dépend de la personne (où ranger le fonctionnel, contrôles de ménage propres, où chercher une réponse) est dans les sections *Rangement*, *Ménage* et *Sources* de `conventions.md`, lues à la demande (donc hors du budget de la mémoire chaude). `dotfiles brain skills update` compare les skills du dépôt au modèle et propose le remplacement, sans rien écraser sans accord.

### 4. Passer du local au distant

`dotfiles brain remote <adresse> [--account C]` : vérifie que le dépôt distant est vide, pousse la branche principale et les branches de revue (rien n'est déplacé si le push échoue), puis range le dépôt dans le dossier du compte, retire l'identité locale, refait les liens et met la config à jour. Un dépôt distant qui a déjà un historique est refusé : fusionner deux historiques est une décision humaine.

### 5. Relire les branches de revue en local

`dotfiles brain merge` liste les branches de revue en attente (avec leur diffstat), `merge <branche>` ou `--all` les fusionne avec `--no-ff`. Refusé si la branche touche autre chose que ce que la revue a le droit de modifier (`memoire/`, `skills/`, `inbox/`, `.usage/`, `log.md`, `archives/`), si le dépôt a des modifications non commitées ou n'est pas sur sa branche principale.

### 6. Le cockpit demande un dépôt distant

Le cockpit travaille dans son propre clone par git : il refuse de s'activer en mode local.

## Conséquences

- Mode local : ni sauvegarde ni partage entre machines. C'est le prix du choix, et `dotfiles status` le rappelle.
- Hors d'un dossier de compte, git refuse de commiter (`useConfigOnly`) : le dépôt local porte sa propre identité (`Dotfiles brain`), retirée par `brain remote`.
- Les skills du modèle sont à maintenir à un seul endroit : ce dépôt.
