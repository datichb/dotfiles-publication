# Décisions techniques (ADR)

[← README](../../README.md)

Une ADR explique un choix de structure : le contexte, ce qui a été décidé, et ce que ça change. Elle s'écrit avant le code, ne se réécrit pas, et une décision qui en remplace une autre le dit dans son statut. Les choix fonctionnels (ce que l'outil doit faire, pour qui) vivent ailleurs.

| N° | Décision | Statut |
|---|---|---|
| [0001](0001-mac-declaratif.md) | Un Mac déclaratif : catalogue d'outils, dérive et nettoyage | accepté |
| [0002](0002-config-agents-ia.md) | Config des agents IA : garde-fous partagés, serveurs MCP et config Claude Code transportée | accepté |
| [0003](0003-modules-brain-cockpit.md) | Des modules indépendants : socle, brain et cockpit | accepté |
| [0004](0004-casquettes-et-acces.md) | Casquettes, trousseau par casquette et connecteurs partagés | accepté |
| [0005](0005-cockpit-architecture.md) | Cockpit : architecture, sécurité locale et découpage | accepté |
| [0006](0006-brain-local-puis-distant.md) | Module brain : local d'abord, distant quand on veut | accepté |
| [0007](0007-comptes-ia-par-casquette.md) | Comptes IA multiples, filtrés par casquette | accepté |
| [0008](0008-strategie-de-tests.md) | Stratégie de tests : pertinents et rapides, fonctionnels d'abord | accepté |
| [0009](0009-portee-des-skills.md) | Portée des skills : global, casquette, projet | accepté |
| [0010](0010-polices-du-cockpit.md) | Polices de l'interface du cockpit | accepté |
| [0011](0011-quitter-une-casquette.md) | Quitter une casquette | accepté |
| [0012](0012-un-depot-de-contexte-par-casquette.md) | Un dépôt de contexte par casquette, plus tard | accepté, mise en œuvre différée |
| [0013](0013-reglages-macos-declares.md) | Réglages macOS déclarés | accepté |
| [0014](0014-plusieurs-macs.md) | Plusieurs Macs : comparer, et suivre ses autres Macs | accepté |
| [0015](0015-preuve-de-pull-request.md) | Preuve de pull request à la mise à jour | accepté |
| [0016](0016-jeton-agent-rattache.md) | Le jeton des agents, rattaché à son compte | accepté |
| [0017](0017-hooks-des-projets.md) | Les hooks des projets (husky) à côté de ceux de dotfiles | accepté |
| [0018](0018-modele-local.md) | Un serveur de modèles local, compte LiteLLM à une adresse locale | accepté |
| [0019](0019-publication.md) | Un dépôt de publication public, un instantané par version | accepté |
| [0020](0020-livraison-homebrew.md) | Livrer dotfiles par Homebrew | accepté |

Les numéros cités (`#123`) renvoient au suivi de l'atelier, privé : ils datent chaque décision, sans être nécessaires pour la comprendre.

Écrire la suivante : le numéro suivant, `NNNN-titre-court.md`, sections Contexte, Décision, Conséquences ([Contribuer](../contribuer.md#règles)).
