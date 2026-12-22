---
name: query
description: Cherche dans le dépôt de contexte ce qu'il contient déjà sur un sujet, un projet ou une préférence. À utiliser quand le propriétaire du dépôt demande « qu'est-ce que je sais sur… », « on avait décidé quoi pour… », ou avant de lui reposer une question qu'il a peut-être déjà tranchée.
metadata:
  casquette: commun
  epingle: true
---
# Interroger le dépôt de contexte

Dépôt : le répertoire qui contient `skills/`.

1. **Chercher, du plus précis au plus large** :
   - `projets/<nom>.md` si un projet est en jeu ;
   - `.compile/<casquette>/INDEX.md` (une ligne par fait, casquette et commun), puis seulement les faits utiles ; `grep -ril` dans `memoire/` si l'index n'est pas là ; `archives/` seulement pour l'historique ;
   - `log/` et `archives/` pour savoir quand et pourquoi quelque chose a changé.
2. **Si la réponse n'est pas ici** : le dire, puis indiquer où elle devrait être selon `references/sources.md` (à lire seulement dans ce cas), et y chercher si c'est possible.
3. **Répondre** en citant les fichiers utilisés (`memoire/perso/xxx.md`, date de création). Un fait ancien ou contredit ailleurs est signalé comme tel.
4. Si la recherche révèle une contradiction ou un fait dépassé, proposer de lancer la skill `lint`.
