# ADR 0011 — Quitter une casquette

- Statut : accepté
- Date : 2026-12-19
- Complète : [ADR 0004](0004-casquettes-et-acces.md) (casquettes et accès)
- Liée à : issue #198

## Contexte

- Une casquette correspond souvent à un employeur. En partant, il faut révoquer les jetons, retirer les comptes, leurs clés de signature, le trousseau de la casquette, ses connecteurs et décider du sort de son contenu dans le dépôt de contexte.
- `dotfiles casquette remove` retirait la casquette de `casquettes.toml` en laissant ses comptes : ils relevaient alors de `commun`, et leurs jetons devenaient lisibles depuis toutes les casquettes (jusqu'à un `secret migrate`). C'est l'inverse de ce qu'on veut au départ.
- `casquettes.toml` est partagé entre les Macs, alors que les comptes et les trousseaux sont propres à chaque Mac.

## Décision

1. **`casquette remove` refuse une casquette qui cite encore des comptes**, et renvoie vers `set account … casquette <autre>` ou `casquette quitter`. Le cockpit refusait déjà une casquette non vide ; la ligne de commande s'aligne.
2. **`dotfiles casquette quitter <nom>`** traite, sur ce Mac, chaque élément avec ton accord :
   - par compte : révocation du jeton par l'API quand l'hébergeur le permet (GitLab : `DELETE /personal_access_tokens/self`), sinon le lien de la page de révocation ; puis retrait du compte (config, jeton, date d'expiration, dossier sur demande) et de sa clé de signature ;
   - les comptes retirés sont enlevés de la casquette (`forget`), **jamais rendus à `commun`** ;
   - suppression du trousseau `secrets-<nom>` ;
   - contenu du dépôt de contexte (`memoire/<nom>/`, `skills/<nom>/`, `<nom>/`) : archivé dans `archives/memoire/`, `archives/skills/`, `archives/vault/`, retiré, ou gardé. Les dossiers sont listés avant le choix (le relu), puis un seul commit est poussé, comme les autres commandes de casquettes. Un retrait laisse le contenu dans l'historique git : le dire, pas le réécrire ;
   - enfin, la casquette (et ses connecteurs listés), puis régénération des configs des agents.
3. **Une casquette dont des comptes vivent sur d'autres Macs reste déclarée.** On lance `casquette quitter` sur chacun ; le dernier la retire. Ainsi aucun Mac ne voit ses comptes passer à `commun`.

## Conséquences

- Plus de chemin qui élargit l'accès d'un jeton en partant.
- La révocation reste manuelle pour GitHub (pas d'API pour qu'un jeton se révoque lui-même) et pour les passerelles IA : la commande donne le lien.
- Les clés de signature déclarées chez l'hébergeur et les connecteurs rattachés par `acces/connecteurs.toml` restent à retirer à la main ; la commande le rappelle.
