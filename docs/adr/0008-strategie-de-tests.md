# ADR 0008 — Stratégie de tests : pertinents et rapides, fonctionnels d'abord

- Statut : accepté
- Date : 2026-12-14
- Complète : [ADR 0005](0005-cockpit-architecture.md) (§ 6, tests de l'interface)

## Décision

Le but est une suite **pertinente** et **rapide**. Ces règles se jugent au cas par cas, pas au nombre d'asserts.

- **Fonctionnel au maximum** : un test décrit ce que fait l'utilisateur et vérifie ce qu'il peut observer (fichiers, dépôt git, réponses de l'API).
- **Unitaire évité autant que possible** : seulement pour une règle qu'un parcours ne peut pas atteindre raisonnablement, ou à un coût sans rapport (typiquement une règle de sécurité ou de perte de données).
- **Pertinent** : un test doit échouer pour une régression qui gênerait l'utilisateur. Pas de doublon entre deux niveaux ; un comportement déjà couvert par un parcours y gagne une condition plutôt qu'un test à part.
- **Rapide** : mesurer avant d'optimiser (`TIMING=1 tests/run.sh`). Les parties tournent en parallèle, la plus longue fixe la durée : les garder équilibrées.

## Conséquences

- L'interface du cockpit se teste par des parcours dans un vrai navigateur (`tests/ui/parcours.mjs`, Playwright sans navigateur embarqué), à partir de ce que l'utilisateur voit et de ce qui reste dans le dépôt. Ses dépendances sont dans `tests/ui/`, à part de `cockpit/ui`, pour ne pas s'installer avec le module.
- La partie est facultative (node, dépendances, navigateur) : sautée, elle est signalée dans le bilan, jamais comptée comme réussie.
- `cockpit/ui` ne garde que deux tests unitaires : un fragment d'adresse fabriqué, et l'envoi de corrections sur un fichier non modifiable.
- Les parcours des casquettes et du cockpit ont leurs propres parties, sorties de `brain`, qui fixait la durée de la suite.
