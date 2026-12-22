# ADR 0014 — Plusieurs Macs : comparer, et suivre ses autres Macs

- Statut : accepté
- Date : 2026-12-20
- Complète : [ADR 0001](0001-mac-declaratif.md) (le Mac déclaré), [ADR 0006](0006-brain-local-puis-distant.md) (dépôt local puis distant)
- Tient compte de : [ADR 0012](0012-un-depot-de-contexte-par-casquette.md) (un dépôt par casquette, plus tard)
- Liée à : issue #221

## Contexte

Avec deux Macs (pro et perso, ou un ancien et un neuf), le catalogue, les langages, les serveurs MCP et les réglages divergent sans qu'on le voie. L'export (`dotfiles export`) permet déjà de recopier un Mac, mais pas de voir ce qui diffère. Le dépôt de contexte distant est le seul endroit que tous tes Macs partagent déjà.

## Décision

1. **`dotfiles compare <export>`** compare ce Mac à un export, chiffré ou non : catalogue, langages, serveurs MCP (noms), outils IA, réglages macOS, noms des comptes. Lecture seule. Ce qui ne se trouve que dans l'export peut être ajouté à ce Mac (`--aligner`, une question par élément) : outils du catalogue, langages, réglages. Le reste est donné sous forme de commande.
2. **Option : suivre ses autres Macs** (`dotfiles set brain machines on`, dépôt de contexte distant seulement). Chaque Mac écrit son état dans `machines/<mac>.toml` du dépôt de contexte, à chaque `dotfiles brain sync` : un commit seulement si quelque chose a changé. `status` montre l'écart avec chacun des autres Macs, `dotfiles compare <mac>` le détaille et sait aligner.
3. **Ce qui est écrit dans `machines/`** : catalogue (source et nom), langages (nom et version), noms des serveurs MCP, outils IA, réglages macOS déclarés. **Jamais** les comptes, logins, emails, hôtes, adresses de passerelles, commandes des serveurs MCP ni aucun jeton. Le fichier passe par le même contrôle de secrets que l'export.
4. **Les agents ne le chargent pas** : `machines/` n'est ni dans la mémoire ni dans les fiches de projet, et n'entre dans aucun budget de contexte.
5. **Avec un dépôt par casquette** (ADR 0012), `machines/` ira dans le dépôt de la casquette `commun`, qui reste partagé entre tous tes Macs.

## Conséquences

- Un outil installé sur un Mac et pas sur l'autre se voit dans `status`, sans rien imposer : aligner reste un choix, élément par élément.
- Le dépôt de contexte reçoit un commit par Mac quand son état change, pas à chaque synchronisation.
- `clean` ne propose pas d'aligner sur un autre Mac : il nettoie ce Mac selon sa propre config. L'alignement passe par `compare --aligner`.
