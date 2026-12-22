# ADR 0013 — Réglages macOS déclarés

- Statut : accepté
- Date : 2026-12-19
- Complète : [ADR 0001](0001-mac-declaratif.md) (le Mac déclaré)
- Liée à : issue #217

## Contexte

L'ADR 0001 décrit le Mac voulu, mesure l'écart et nettoie sur accord, mais seulement pour les outils. Les réglages du Mac (Dock, Finder, clavier, captures d'écran) se refont à la main à chaque installation. Ils s'écrivent avec `defaults`, dont les domaines et les clés sont peu lisibles et changent parfois d'une version de macOS à l'autre.

## Décision

1. **Un petit catalogue nommé en français** (`DOTFILES_PREFS` dans `common.sh`). Une ligne par réglage : nom (`dock.masquer`), domaine et clé `defaults`, type, appli à relancer, description. On ne déclare que ce qui est au catalogue. Un réglage s'ajoute au catalogue quand quelqu'un en a besoin, une ligne et un test à la fois. Il n'y a pas de passage brut `domaine clé valeur`, qui rendrait la liste illisible et invérifiable.
2. **La valeur voulue est dans la config** (`[data.prefs]` de `chezmoi.toml`), comme le catalogue d'outils. L'export l'emporte, l'import la réapplique.
3. **Même cycle que les outils** : `pref add` applique et déclare ; `status` montre l'écart (le niveau passe à « à regarder ») ; `clean` propose, réglage par réglage, de remettre la valeur voulue ou d'adopter l'actuelle ; `pref remove` cesse de déclarer, sans rien remettre.
4. **Rien de lancé au démarrage du shell, rien de forcé.** dotfiles n'écrit un réglage que sur une commande explicite (`pref add`, `pref sync`, `clean`, `import`).

## Conséquences

- Un Mac neuf retrouve ses réglages par `install.sh --from <export>`.
- Un réglage changé dans les Réglages Système apparaît dans `status` : c'est voulu, comme un outil installé à la main. Adopter la nouvelle valeur règle l'écart en une touche.
- L'habillage du terminal (#236) pourra prendre la forme d'un réglage de ce catalogue.
- La lecture passe par `defaults read`, un appel par réglage déclaré, pendant que `status` fait ses collectes en parallèle.
