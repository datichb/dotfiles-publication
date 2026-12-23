# ADR 0019 — Un dépôt de publication public, un instantané par version

- Statut : accepté
- Date : 2026-12-22
- Liée à : #53 (CI), dépôt `datichb/dotfiles-publication`

## Contexte

L'atelier (ce dépôt) est privé : il porte l'historique complet, les issues, les recherches et les essais. D'autres personnes veulent installer dotfiles et lire sa documentation sans accès à l'atelier. Rendre l'atelier public exposerait tout son historique, y compris d'anciens états jamais relus pour ça. Il faut une copie publique qui ne montre que ce qui est publié, et qui prouve qu'elle est testée.

## Décision

1. **Trois dépôts** : l'atelier, privé (le travail) ; `datichb/dotfiles-publication`, public (le code versionné, la doc, la CI) ; `datichb/homebrew-tap`, public (les formules Homebrew, une étape suivante).
2. **Un instantané par version.** Le dépôt public n'a pas l'historique de l'atelier : chaque version y est un seul commit, l'état de `origin/main` de l'atelier. `publication/publier.sh` le prépare et l'envoie ; l'étiquette et la release sont créées par `version.yml` quand la CI est verte sur ce commit (seul job avec le droit d'écrire, et seulement les étiquettes et releases).
3. **Numéro par date** : `vAAAA.MM.JJ`, comme les rubriques de `NOUVEAUTES.md` ; `.2`, `.3` pour une deuxième publication le même jour. Le numéro est écrit dans un fichier `VERSION` de l'instantané.
4. **Contenu** : tout ce que suit git, sauf `docs/recherche/` (notes de travail) et `publication/` (l'outil lui-même). Les liens vers les recherches deviennent du texte simple ; le script refuse de publier s'il en reste un. Rien de personnel ni d'interne (noms, machines, services du mainteneur ou de son travail) : le script refuse aussi un instantané qui contient un motif de `publication/interdits`, liste qui reste dans l'atelier.
5. **Auteur** : les commits publiés portent l'identité du compte GitHub du mainteneur, auteur et committer, comme ses autres commits (l'identité git du clone public, rangé dans le dossier de ce compte).
6. **Une seule CI pour les deux dépôts** (`ci.yml` sous Linux, `ci-macos.yml` à part : ses machines se font parfois attendre, la release ne suit que Linux). Elle se règle selon la visibilité du dépôt : privé, les minutes sont comptées (étiquette `ci`, versions, bouton) ; public, elles sont gratuites : tout push et toute PR passent sous Linux, chaque push sur `main` aussi sous macOS.

## Conséquences

- Les numéros d'issues cités dans la doc (`#123`) renvoient à l'atelier, invisibles du public. Acceptable pour l'instant ; à reprendre avec la doc publique.
- Une correction faite directement dans le dépôt public serait écrasée par la version suivante : tout part de l'atelier.
- Licence MIT (`LICENSE`), choisie le 22/12/2026.
- La doc publique est le site GitHub Pages du dépôt public, sur `dotfiles.datiche.fr` (fichier `CNAME`), rendu depuis la racine de `main` (`_config.yml` exclut le code) : le README sert d'accueil, les liens et ancres de GitHub y marchent tels quels.
- Étape suivante : la livraison par Homebrew (formule dans le tap, `dotfiles update` qui suit les versions publiées).
- Écarté : rendre l'atelier public (historique entier exposé) ; un miroir synchronisé commit par commit (même problème, et chaque commit à relire).
