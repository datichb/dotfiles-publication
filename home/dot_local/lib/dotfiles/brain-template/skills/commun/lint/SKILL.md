---
name: lint
description: Fait le ménage dans le dépôt de contexte — contradictions, doublons, faits dépassés, liens cassés, budget de la mémoire chaude, secrets. À utiliser quand le propriétaire du dépôt demande un ménage, une vérification ou un « lint » de sa mémoire, ou une fois par mois.
metadata:
  casquette: commun
  epingle: true
---
# Faire le ménage

Ne rien supprimer : proposer, et appliquer seulement ce que le propriétaire accepte. Dépôt : le répertoire qui contient `skills/`. Format des fichiers : `conventions.md`.

1. **Contrôle automatique** : lancer `dotfiles brain lint` (secrets, en-têtes, budget, casquettes) et reprendre ses résultats.
2. **Secrets d'abord** : chercher tout ce qui ressemble à une valeur de jeton, mot de passe ou clé (préfixes `ghp_`, `github_pat_`, `glpat-`, `sk-`, `xox`, longues chaînes aléatoires), et les caractères Unicode invisibles. Un résultat : s'arrêter et alerter.
3. **Budget de la mémoire chaude** : `AGENTS.md` et mémoire chaude ≤ 4 000 caractères par casquette (`wc -m`), alerte à 80 %. Au-delà, proposer quoi condenser.
4. **Faits** (`memoire/`) :
   - doublons ou quasi-doublons : proposer une fusion ;
   - contradictions : les montrer côte à côte, demander lequel est vrai ;
   - faits sans en-tête (`source`, `resume`) : les compléter ;
   - faits remplacés encore dans `memoire/` : les déplacer dans `archives/`.
5. **Skills** : deux skills qui font la même chose ; une skill sans `name` ou `description` ; une skill avec des scripts jamais relus.
6. **Liens** : liens internes vers des fichiers absents.
7. **Inbox** : nombre d'éléments en attente ; proposer de lancer `ingest`.
8. **Contrôles propres au dépôt** : appliquer ceux de `references/menage.md`.
9. **Rendre compte** en une liste courte (problème, fichier, proposition), puis une ligne en haut de `log/AAAA-MM.md` pour ce qui a été appliqué.
