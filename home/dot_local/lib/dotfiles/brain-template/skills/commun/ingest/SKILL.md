---
name: ingest
description: Range dans le dépôt de contexte une idée, une source ou le contenu de inbox/. À utiliser quand le propriétaire du dépôt demande de retenir, noter ou ranger quelque chose, ou de traiter son inbox.
metadata:
  casquette: commun
  epingle: true
---
# Ranger dans le dépôt de contexte

Dépôt : le répertoire qui contient `skills/`. Règles de rangement : `references/rangement.md`. Format d'un fait : `conventions.md` (seulement pour écrire un fait).

1. **Pour chaque élément** (ce qui vient d'être dit, ou chaque fichier de `inbox/`), choisir sa place selon `references/rangement.md`, et s'arrêter au premier choix qui convient. Un doute : le laisser dans `inbox/` et le dire.
2. **Avant d'écrire un fait** : chercher s'il existe déjà (lire `.compile/<casquette>/INDEX.md`, puis `grep -ri` si besoin). S'il est dépassé, le déplacer dans `archives/` (avec `remplace_par:`) plutôt que de le supprimer.
3. **Casquette** : celle de la session en cours ; `commun` seulement si c'est vrai partout.
4. **Ne retiens pas** : l'avancement d'une tâche, une erreur passagère, le récit d'une tâche ponctuelle, un échec non résolu, une critique d'un outil.
5. **Jamais de secret** : le nom d'un secret, oui ; sa valeur, jamais. Dans le doute, ne pas écrire.
6. **Finir** : une ligne en haut de `log/AAAA-MM.md`, puis montrer ce qui a été rangé et où. Pour valider (commit direct, branche, pull request), suivre la section *Écrire dans ce dépôt* de `conventions.md`.
