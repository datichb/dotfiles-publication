---
name: adr
description: Rédige une ADR (décision d'architecture) dans le dépôt du projet en cours, au format du projet, sur une branche à relire. À utiliser quand on demande d'écrire, d'ajouter ou de faire une ADR, ou de consigner une décision technique qui vient d'être prise.
metadata:
  casquette: commun
  epingle: false
---
# Écrire une ADR

Une décision **technique** se consigne dans le dépôt du projet en cours, jamais dans le dépôt de contexte. Une décision fonctionnelle (ce que l'outil doit faire, pour qui) n'est pas une ADR : le dire et ne rien écrire ici.

1. **Où** : `docs/adr/`, sinon le dossier que nomment `README`, `AGENTS.md` ou `CLAUDE.md` du projet (`doc/adr/`, `adr/`…). Leurs règles priment sur celles-ci. Aucun dossier : proposer `docs/adr/` et attendre l'accord avant de le créer.
2. **Format** : lire les deux ADR les plus récentes et reprendre leur langue, leur en-tête et leurs sections. Aucune ADR : le format ci-dessous.
3. **Numéro et nom** : le plus grand numéro existant + 1, sur 4 chiffres ; `NNNN-titre-court.md` (minuscules, tirets, sans accent).
4. **Contenu, court** : seulement ce qui a été dit ou décidé dans la conversation, rien d'inventé. Une zone floue (une option pas tranchée, une conséquence incertaine) : poser la question avant d'écrire. Les options écartées, une ligne chacune, si elles ont été discutées. Pas de récit de la session ni de détail d'implémentation.
5. **Une ADR remplacée** : changer seulement son statut (« remplacée par NNNN ») et lier la nouvelle ; ne jamais réécrire son contenu.
6. **Jamais de secret** : le nom d'un secret, oui ; sa valeur, jamais.
7. **Valider** : une branche `adr/NNNN-titre`, jamais la branche principale ; un commit au format de commit du projet ; puis la pull request (ou le dire si l'outil manque). Montrer le chemin du fichier et le lien.

Format par défaut :

```markdown
# ADR NNNN — Titre

- Statut : accepté (proposé si la décision n'est pas encore prise)
- Date : AAAA-MM-JJ

## Contexte
Pourquoi décider maintenant : le problème, les contraintes.

## Décision
Ce qui est choisi, au présent ; numéroter s'il y a plusieurs points.

## Conséquences
Ce que ça change, les limites acceptées, ce qui est écarté.
```
