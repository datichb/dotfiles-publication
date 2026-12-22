# ADR 0012 — Un dépôt de contexte par casquette, plus tard

- Statut : accepté, mise en œuvre différée
- Date : 2026-12-19
- Complète : [ADR 0004](0004-casquettes-et-acces.md) (casquettes et accès), [ADR 0006](0006-brain-local-puis-distant.md) (dépôt local puis distant)
- Liée à : issue #196 ; mise en œuvre : #271

## Contexte

Chaque utilisateur a son propre dépôt de contexte. La question porte sur ce que contient **un** dépôt :

- Le dépôt contient toutes les casquettes d'un même utilisateur (`memoire/pro`, `memoire/perso`, fiches de projets, `casquettes.toml`). L'ADR 0004 promet qu'une session pro ne voit ni la mémoire, ni les connecteurs, ni les jetons perso : c'est vrai pour ce qui est **chargé** au début de session, pas pour ce qui est **accessible**. Le clone contient tout, et l'agent connaît son chemin : une session pro peut lire `memoire/perso`, et l'inverse.
- Le dépôt distant est unique, chez l'hébergeur du compte choisi par `module add brain`. Le contenu pro (mémoire, fiches des projets de l'entreprise) peut donc vivre sur un compte personnel, ce qu'une règle d'employeur peut interdire.
- La mémoire de `commun` (dont le bloc « profil ») part vers la passerelle IA de chaque casquette, y compris celle de l'entreprise, qui peut journaliser les requêtes.

Trois options étaient sur la table : **A** assumer un seul dépôt et l'écrire ; **B** un dépôt par casquette ; **C** un clone partiel par casquette (`sparse-checkout`), qui règle l'accès mais pas l'hébergement.

## Décision

1. **Cible : un dépôt par casquette (B).** `casquettes.toml` désigne le dépôt de chaque casquette (le pro chez l'hébergeur de l'entreprise) ; `commun` reste dans le dépôt principal. Synchronisation, revue, compilation de la mémoire et cockpit travaillent par dépôt, et une session ne clone et ne voit que le dépôt de sa casquette et `commun`.
2. **Pas tout de suite.** Le contenu pro n'est migré qu'une fois l'hébergement prêt (un hébergeur git accepté pour ce contenu) et la règle de l'employeur vérifiée, comme prévu par le suivi du second cerveau (#117). D'ici là, la situation actuelle (A) vaut, et elle est **écrite** dans `brain.md` et `securite.md` : où vit le contenu pro, ce qu'un agent peut lire, ce que reçoit chaque passerelle.
3. **C n'est pas retenue** : elle compliquerait la synchro sans régler l'hébergement, qui est le vrai sujet.

## Conséquences

- En attendant, ne mets dans le dépôt de contexte que du contenu pro que ton employeur accepte de voir sur l'hébergeur de ce dépôt.
- La mise en œuvre de B touche brain (synchro, revue, compilation, hook de début de session, plugin opencode), le cockpit (lecture et écriture par dépôt) et `casquette quitter` (archiver ou abandonner le dépôt d'une casquette devient plus simple). Elle se fera dans #271, après la migration du second cerveau.
- `commun` continue d'aller partout : c'est voulu, et la doc le dit.
