# Conventions

Lu seulement pour écrire dans ce dépôt (revue de session, skill `ingest`) et par toi. Les règles de rangement, de ménage et de sources sont dans `skills/<nom>/references/`, à adapter à ta façon de travailler.

## Langue et noms

- Fichiers et dossiers en minuscules, mots séparés par des tirets, sans accents : `projets/mon-projet.md`.
- Dates au format `AAAA-MM-JJ`.

## Un fait (`memoire/<casquette>/<sujet>.md`)

Un fait par fichier, court, vrai tant qu'il n'est pas remplacé.

```markdown
---
source: manuel              # ou : revue / <machine> / <session>
resume: une ligne qui dit de quoi parle le fait
epingle: false              # true : chargé à chaque session (budget serré) ; sinon trouvé par l'index
bloc: notes                 # profil (qui je suis, préférences) | notes (environnement, pièges)
---
Une phrase ou deux, sans secret.
```

- La casquette est le dossier (`memoire/<casquette>/`) ; la date est dans l'historique git ; un fait dépassé est déplacé dans `archives/` (jamais supprimé), avec `remplace_par:` en en-tête si un autre fait le remplace.
- `dotfiles brain compile` génère `.compile/<casquette>/INDEX.md` (une ligne par fait, puis une ligne par fiche `projet`, `area` et `doc` avec son `resume`) et la mémoire chaude (faits épinglés, blocs profil et notes).
- Le nom dit le sujet, pas la date : `memoire/perso/format-des-reponses.md`.
- `memoire/commun/` : ce qui est vrai pour toutes les casquettes.

## Une fiche projet (`projets/<nom>.md`)

Créée par la skill `ingest`, avec le nom choisi par l'utilisateur. En-tête `casquette` et `depots:` (noms des dépôts git du projet, séparés par des virgules), puis : liens (documentation, dépôts), état en une ligne, décisions clés en quelques puces. Pas plus d'un écran.

## Une fiche du vault (projets, areas, décisions, docs, journal, ressources)

Une fiche est un fichier Markdown avec un en-tête court, en français.

```markdown
---
type: projet                # projet | area | decision | doc | journal | ressource
statut: actif               # actif | en pause | terminé | archivé
resume: une ligne qui dit de quoi parle la fiche
tags: [exemple, autre]
liens:                      # dépôt GitHub, issues
  - https://github.com/<compte>/<depot>
---
```

Types :

| Type | Contenu |
|---|---|
| `projet` | un projet suivi du début à la fin |
| `area` | un domaine durable, sans fin (5 à 8 au maximum par casquette) |
| `decision` | une décision fonctionnelle, avec son contexte |
| `doc` | une documentation privée |
| `journal` | une entrée datée |
| `ressource` | une source ou une référence à garder |

Arborescence, une racine par casquette :

- `<casquette>/projets/<slug>/_projet.md` : la fiche d'un projet, avec ses autres fichiers à côté.
- `<casquette>/areas/<slug>/_area.md` : la fiche d'une area.
- `journal/` : une entrée par jour ou par mois.
- `ressources/` : les ressources, une fiche chacune.
- `assets/` : les pièces jointes (images, PDF), Git LFS prévu.

Règles :

- Liens Markdown avec un chemin relatif à la fiche (texte entre crochets, chemin entre parenthèses), jamais de wikilinks à doubles crochets.
- Le slug suit les règles de nommage ci-dessus.
- Les ADR d'un outil restent dans le dépôt de l'outil ; seule la documentation privée vit dans le vault.
- L'index ne liste que les fiches de la casquette et de `commun`, jamais celles d'une autre casquette ; les fiches `archivé`, `decision`, `journal` et `ressource` n'y figurent pas. La mémoire chaude reste limitée aux faits épinglés.
- Les fiches projet (`projets/<nom>.md`) décrites plus haut restent valables tant que le vault n'est pas migré.

## Une skill (`skills/<portée>/<nom>/SKILL.md`)

Rangée par portée : `skills/commun/` (toutes les sessions), `skills/<casquette>/` (les dossiers de cette casquette) ou `projets/<projet>/skills/<nom>/` (un seul projet) ; archivée dans `archives/skills/<portée>/` (`archives/skills/projet-<projet>/` pour un projet). Quand un nom existe dans plusieurs portées, la plus précise l'emporte : projet, puis casquette, puis commun. Un ancien dépôt à plat (`skills/<nom>/`) se range avec `dotfiles brain skills migrate`.

Format [Agent Skills](https://agentskills.io) : `name` et `description` dans l'en-tête, plus `metadata.epingle`. Une skill venue avec un projet et adoptée (`dotfiles brain skills adopt`) porte `metadata.origine: projet` : elle est suivie et signalée, jamais archivée, déplacée ni modifiée automatiquement. Celles que tu crées toi-même dans une portée sont gérées : inutilisées 30 jours, elles sont archivées par la revue (sauf épinglées). Une skill qui contient des scripts n'est jamais validée sans relecture.

## Le journal (`log/AAAA-MM.md`)

Un fichier par mois ; une ligne par entrée, la plus récente en haut : `- AAAA-MM-JJ · <qui> · <quoi>`.

## Écrire dans ce dépôt

- Tes propres modifications : commit direct sur `main`.
- Celles d'un agent : une branche relue avant d'être fusionnée (`dotfiles brain status`, puis `dotfiles brain merge <branche>`), ou une pull request si le dépôt est distant.
- Jamais de secret : le nom d'un secret, oui ; sa valeur, jamais.
