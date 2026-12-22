# ADR 0016 — Le jeton des agents, rattaché à son compte

- Statut : accepté
- Date : 2026-12-21
- Remplace : le champ `agent_account` (#179)
- Liée à : la remarque faite pendant la recette (#243) : un dossier `~/workspace/gitlab-pro-agent` sans raison d'être

## Contexte

Pour qu'un agent IA n'ait qu'un jeton réduit (#179), un compte git pouvait désigner un **autre compte** (`agent_account`), même type et même hôte, dont le jeton servait aux agents. Ce second compte héritait de tout ce qu'a un compte : un dossier dans `~/workspace`, une identité git, une ligne dans `account list`, une place dans les casquettes. Rien de cela n'a de sens : on ne clone rien « dans » le jeton d'un agent, et il appartient au même compte.

## Décision

1. **Un compte git a au plus deux jetons** : le sien, et celui de ses agents. Le second est un secret nommé `<compte>--agent`, rangé dans le même trousseau que le compte (sa casquette). Le champ `agent = "on"` du compte dit qu'il existe ; le dossier, l'identité et l'hôte sont ceux du compte.
2. **`dotfiles account agent <compte>`** le pose : saisie masquée, expiration et droits lus chez l'hébergeur (des droits larges sont signalés), même contrôle que `secret set`. `--retirer` l'enlève.
3. **Tout ce qui touche un jeton le suit** : résolution pour git, `gh` et `glab` quand l'appelant est un agent (jamais de repli sur le jeton du compte s'il manque), `status` et la barre des menus (expiration, renouvellement), `token renew <compte>--agent`, `incident`, `account remove` et `casquette quitter` (révoqué et retiré avec le compte).
4. **Migration sans ressaisie** : un compte qui a encore `agent_account` est converti à la prochaine `dotfiles update` (ou par `dotfiles account agent <compte>`). Le jeton passe dans `<compte>--agent` avec son expiration ; l'ancien compte est retiré de la config, du trousseau et des casquettes ; son dossier est supprimé s'il est vide, sinon signalé.
5. `set account <compte> agent_account …` est refusé, avec le renvoi vers `account agent`.

## Conséquences

- Plus de dossier, d'identité ni de ligne de compte pour un jeton d'agent.
- Un nom de compte ne peut plus finir par `--agent` (réservé).
- Les garanties de #179 ne changent pas : jeton réduit pour les agents, aucun repli sur le jeton complet.
