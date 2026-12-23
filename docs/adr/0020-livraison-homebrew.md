# ADR 0020 — Livrer dotfiles par Homebrew

- Statut : accepté
- Date : 2026-12-22
- Liée à : ADR 0019 (publication), dépôt `datichb/homebrew-tap`

## Contexte

Depuis l'ADR 0019, n'importe qui peut cloner le dépôt public. Mais `dotfiles update` n'accepte que des commits signés par une clé de confiance de *son* Mac, ou fusionnés par GitHub avec une PR prouvée : une version publiée par le mainteneur est refusée, et la doc doit conseiller `--no-verify`. Il manque une livraison qui vérifie chaque version sans demander à chacun de faire confiance à la clé du mainteneur, et qui s'installe en une commande.

## Décision

1. **Une formule `dotfiles` dans le tap** `datichb/homebrew-tap` (public, un tap pour tous les outils du mainteneur) : `brew install datichb/tap/dotfiles`. Elle télécharge l'archive de l'étiquette publiée (`…/dotfiles-publication/archive/refs/tags/vAAAA.MM.JJ.tar.gz`), vérifie son empreinte (`sha256` écrit dans la formule), et pose l'instantané dans `libexec`. Dépendances : `chezmoi` et `git` ; le reste du socle reste installé par `install.sh`.
2. **Le dépôt source est la copie de Homebrew.** `install.sh`, lancé depuis `$(brew --prefix)/opt/dotfiles/libexec`, écrit ce chemin dans `sourceDir`. `opt/dotfiles` est un lien stable que `brew upgrade` fait pointer vers la nouvelle version : la config n'a jamais à changer.
3. **Deux modes, choisis par la source.** `sourceDir` est un dépôt git : mode « dépôt » (l'atelier, ou un clone), rien ne change. `sourceDir` est sous le préfixe de Homebrew, sans `.git` : mode « Homebrew ».
4. **En mode Homebrew, `dotfiles update`** : `brew update` (le tap), puis s'il y a une nouvelle version, les nouveautés (comparaison des `NOUVEAUTES.md`), `brew upgrade dotfiles`, et le même aperçu `chezmoi diff` avant d'appliquer qu'en mode dépôt. La confiance repose sur le tap : Homebrew refuse une archive dont l'empreinte diffère de la formule. Pas de signature à vérifier côté Mac, donc pas de `--no-verify`.
5. **Retour arrière** (`update --revenir`) : avant `brew upgrade`, la version en place est copiée dans `~/.local/state/dotfiles/precedente/` ; revenir réapplique cette copie (chezmoi avec `--source`) et la note comme écart jusqu'à la mise à jour suivante.
6. **Savoir qu'une version existe, sans réseau lourd** : l'agent de la barre des menus lit la dernière release publique (API GitHub, sans jeton), comme il compte aujourd'hui les nouveautés du dépôt.
7. **dotfiles ne se gère pas lui-même comme un outil.** La formule est épinglée (`brew pin dotfiles`, à l'installation et à chaque mise à jour) : aucun `brew upgrade`, ni celui de dotfiles ni celui de l'utilisateur, ne l'installe sans l'aperçu ; `dotfiles update` la désépingle le temps de sa mise à jour. Elle n'apparaît ni au catalogue d'outils, ni dans les outils hors catalogue, ni dans les mises à jour Homebrew ; `app add`, `app remove`, `app adopt` et `upgrade` la refusent.
8. **Passer d'un clone à Homebrew** : `dotfiles update --vers-homebrew` installe la formule si besoin, l'épingle, fait pointer la config vers sa copie, puis l'aperçu et l'application ; le clone n'est pas touché.
9. **Le tap se met à jour tout seul.** Après la release (ADR 0019, `version.yml`), un job calcule l'empreinte de l'archive et pousse `Formula/dotfiles.rb` dans le tap, avec un jeton fine-grained limité au tap (`Contents` en écriture), rangé en secret `TAP_TOKEN` du dépôt public. Sans ce secret, le job ne fait rien.

## Conséquences

- Un collègue installe en deux commandes (`brew install datichb/tap/dotfiles`, puis `install.sh` que la formule indique) et met à jour avec `dotfiles update`, vérifié, sans clé à échanger.
- L'atelier garde le mode dépôt et ses signatures : la vérification des commits reste la protection du mainteneur.
- Le code doit traiter `sourceDir` sans `.git` partout où il lit le dépôt (`version`, `update`, nouveautés, `doctor`, `uninstall`, l'agent de la barre des menus).
- Le jeton du tap expire (un an) : `dotfiles doctor` ne le voit pas, c'est un secret de GitHub. La release le signale en échouant ; à renouveler comme les autres jetons.
- Le tap est recréé avant d'être public (historique sans données personnelles) ; les formules existantes y sont remises en un commit.
- Écarté : un lanceur Homebrew qui clone le dépôt public (les mises à jour resteraient par git, avec le même problème de signature) ; publier la clé du mainteneur pour que chacun lui fasse confiance (un échange de clé à faire et à révoquer sur chaque Mac).
