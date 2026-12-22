# Cockpit

[← README](../README.md)

Module facultatif (il demande brain et un dépôt distant) : une interface locale pour relire les propositions de la revue et gérer le contenu partagé. Architecture : [ADR 0005](adr/0005-cockpit-architecture.md).

**Dans cette page**

- [Démarrer](#démarrer)
- [Écrans](#écrans)
- [Relire les propositions](#relire-les-propositions)
- [Écrire un fait ou une skill](#écrire-un-fait-ou-une-skill)
- [Casquettes et connecteurs](#casquettes-et-connecteurs)
- [Sécurité](#sécurité)
- [Pour les développeurs](#pour-les-développeurs)

## Démarrer

```bash
dotfiles module add cockpit     # compile l'interface (demande brain et npm)
dotfiles cockpit                # sert sur 127.0.0.1:8731 et ouvre le navigateur ; Ctrl-C l'arrête
dotfiles cockpit relire         # ouvre directement un écran (relire, memoire, skills, connecteurs, casquettes)
dotfiles set cockpit port 9000  # port propre à ce Mac (1 024 à 65 535) ; --port l'emporte pour un lancement
```

Les casquettes et les connecteurs s'y ajoutent, s'y corrigent et s'y retirent aussi ([plus bas](#casquettes-et-connecteurs)).

## Écrans

*Accueil* (tuiles : propositions à relire, budgets de mémoire par casquette, état du dépôt, ce Mac (en lecture seule : le résumé de `dotfiles status`, jetons qui expirent, outils absents ou hors catalogue, réglages qui s'écartent, rappel d'export ; la tuile dit quelle commande lancer, rien ne s'y fait), skills à surveiller, connecteurs et casquettes, activité récente (les derniers commits du clone) ; puis le détail des alertes du contrôle `brain lint`), *Mémoire* (jauge du budget de 4 000 caractères par casquette, liste des faits avec ce qui est épinglé et sa taille, recherche plein texte, ordre au choix dont « épinglés seulement, les plus longs d'abord » pour voir ce qui consomme le budget, détail d'un fait), *Skills* (portée, dernier usage et fraîcheur : à surveiller à 14 jours, à archiver à 30, une skill épinglée jamais ; un sélecteur donne les skills effectives d'un projet ; les portées suggérées par le curateur s'y proposent en un bouton, jamais appliquées seules ; une skill venue avec un projet n'est que signalée, sans archivage ni épingle ; les skills posées à la main sur le Mac sont listées en lecture seule, on les adopte par `dotfiles brain skills adopt` ; une skill adoptée d'un projet porte un badge d'écart avec son original, et son tiroir montre la différence avec « Mettre à jour la copie » ou « Détacher du projet »), *Connecteurs* et *Casquettes* (déclarations de `acces/connecteurs.toml` et `casquettes.toml`, modifiables : voir plus bas).

- **Clavier** : ⌘K (Ctrl K), ou le bouton « Aller à… », ouvre une palette pour aller à un écran, un fait, une skill ou un connecteur (recherche sans accents, flèches puis Entrée). Dans *À relire* : `j` et `k` passent à la proposition suivante ou précédente, `e` édite, `a` accepte, `r` refuse (avec la même confirmation qu'à la souris, et seulement si le bouton est actif). `?` affiche l'aide, Échap ferme.
- Le filtre de casquette, en haut, vaut pour tous les écrans (une casquette et `commun`, chargés ensemble). Chaque casquette a un pictogramme, jamais la couleur seule. Dans *À relire*, une branche ou une note reste visible si elle touche la casquette choisie ou n'en touche aucune ; la casquette d'une fiche projet est celle de son en-tête. L'en-tête n'affiche plus la branche ni le commit du dépôt.
- Hors ligne, le bandeau dit « lecture seule » ; un clone modifié ou divergent est signalé comme conflit de synchronisation.

## Relire les propositions

*À relire* liste les branches `revue/…` (revue de fin de session) et `ingest/…` (fiche projet rangée par un agent avec la skill `ingest`) pas encore fusionnées, et les notes de `inbox/`. Chaque fichier a une phrase de résumé, son diff et le résultat des contrôles (secrets, consignes cachées, Unicode invisible) ; une valeur suspecte n'est jamais affichée.

- **Accepter** fusionne la branche dans `main` (`--no-ff`) et pousse ; **Éditer avant d'accepter** met le texte corrigé dans la fusion ; **Refuser** supprime la branche distante, après confirmation.
- Une **note** se classe en fait `memoire/<casquette>/<nom>.md` (en-tête complété) ou se supprime.
- L'acceptation est refusée en cas de conflit, de contrôle refusé, de nouvelle erreur de `lint`, de fichier hors du périmètre de la revue (celui de `dotfiles brain merge`, plus `projets/<nom>.md` pour une branche `ingest/…`), de lien symbolique, de fichier binaire ou de diff trop long.
- Rien n'est écrit à moitié : push refusé, dépôt injoignable, branche qui a changé depuis la lecture ou clone divergent laissent `main` et le clone tels qu'ils étaient, et tes corrections restent à l'écran.

## Écrire un fait ou une skill

Dans *Mémoire*, créer, corriger (texte, résumé, casquette, épinglage) ou archiver un fait (déplacé dans `archives/`) ; dans *Skills*, corriger un `SKILL.md`, ou créer, déplacer de portée (commun, casquette, projet) et supprimer une skill (confirmation par son nom ; l'archivage reste la voie par défaut). Une skill adoptée d'un projet se met à jour depuis l'original quand seul le projet a changé (du code qui change demande de confirmer qu'il est relu), ou se détache ; en conflit le cockpit ne choisit pas et renvoie à `dotfiles brain skills sync`. Une skill se désigne par son nom et sa portée. Chaque enregistrement est un commit direct sur la branche principale, poussé aussitôt, après les mêmes contrôles et `lint`.

- Refusé, sans rien écrire : contrôle en échec (la valeur n'est jamais affichée), budget qui serait dépassé, fichier changé depuis la lecture, dépôt injoignable, envoi refusé après un second essai. Le texte reste à l'écran.

## Casquettes et connecteurs

Dans *Casquettes*, créer une casquette, corriger ses comptes, sa passerelle IA et la liste de ses connecteurs, ou la retirer. Dans *Connecteurs*, ajouter un serveur MCP, corriger sa casquette, sa portée, sa commande ou son adresse, ses variables et le nom de ses secrets, ou le retirer. Ce que fait `dotfiles casquette …` sur un Mac, le cockpit le fait depuis le dépôt de contexte seul : un commit direct, poussé aussitôt, que les autres Mac reçoivent à leur synchronisation.

- **Les commentaires et l'ordre écrits à la main sont gardés** ; le fichier produit est relu par l'analyseur de la bibliothèque et doit dire exactement ce qui a été demandé, sinon rien n'est enregistré.
- **Pas d'accès à l'état d'un Mac** : le cockpit ne sait pas quels comptes existent ni ce que contient un trousseau. Une casquette créée ici n'a ni trousseau ni compte sur un Mac tant que rien ne s'y applique (`secret init`, `dotfiles set account <compte> casquette <nom>`).
- **Un compte n'a qu'une casquette** ; la passerelle est l'un des comptes de la casquette ; une casquette ne cite que des connecteurs déclarés.
- **Apparence** : chaque casquette a un symbole et une couleur de la palette, donnés à sa création ; le tiroir permet de les changer (un symbole déjà pris par une autre casquette n'est pas proposé). Le cockpit, l'invite du terminal et la barre des menus montrent le même couple.
- **Secrets : des noms seulement, jamais de valeur.** Le nom d'un secret commence par `mcp-<casquette>-<connecteur>` (`mcp-commun-…` sans casquette), comme `dotfiles` l'exige à la génération. Sa valeur se saisit sur chaque Mac (`secret set`). Une valeur filtrée par le contrôle de sécurité n'est jamais renvoyée, et le connecteur concerné ne se corrige alors qu'à la main.
- **Retrait d'une casquette : seulement si elle est vide.** Sans compte, sans connecteur (listé ou rattaché), sans fait, sans skill et sans fiche du vault (archivés compris), sinon l'écran dit ce qu'elle porte encore. Rien ne se supprime que sa déclaration, qui reste dans l'historique git.
- **Retrait d'un connecteur** : sa déclaration et son nom dans les casquettes qui le citent partent dans le même commit. Les secrets déjà saisis restent dans le trousseau de chaque Mac.
- Mêmes refus que les autres écritures : fichier changé depuis la lecture, contrôle en échec, dépôt injoignable.

## Sécurité

- Écoute sur `127.0.0.1` seulement, contrôle des en-têtes `Host` et `Origin` sur chaque requête (DNS rebinding, pages d'une autre origine), politique CSP stricte (seules les polices embarquées avec l'interface sont permises, [ADR 0010](adr/0010-polices-du-cockpit.md)), aucun CORS.
- Un jeton propre au lancement est exigé sur l'API (en-tête `Authorization`, jamais dans l'URL ni sur disque). Il voyage dans le fragment de l'adresse ouverte (`#token=…`), que le navigateur n'envoie jamais ; l'interface le range puis l'efface de la barre d'adresse.
- Le contenu du dépôt, non fiable, n'est jamais inséré comme HTML.
- Un fait où le contrôle trouve un secret, une consigne cachée ou un caractère invisible n'est **jamais rendu** (ni texte, ni résumé, ni en-tête) : l'écran dit seulement la ligne et la nature du problème. Dans les connecteurs, seuls les noms des variables et des secrets sont lus ; les identifiants d'une adresse sont retirés.

## Pour les développeurs

- **Un clone à lui** : `~/.local/state/dotfiles/cockpit/context`, cloné au premier lancement et mis à jour à chaque ouverture (`git fetch`, puis avance en fast-forward seulement ; un clone modifié ou divergent n'est jamais écrasé). Il reprend l'identité et les identifiants du compte git du module brain. Dépôt injoignable : le cockpit démarre en **lecture seule** sur son clone et le dit.
- **API** (`/api/v1`) : `status`, `refresh` (POST, remet le clone à jour), `memoire` (`?casquette=` `&q=`), `memoire/fait?path=`, `memoire/fait/creer`, `…/corriger`, `…/archiver` (POST), `skills` (`?casquette=` ou `?projet=` pour ce qu'on pose dans un projet), `skills/skill?name=`, `skills/ecart?name=` (l'écart d'une skill adoptée d'un projet avec son original, et la différence de son `SKILL.md`) , `skills/non-gerees` (lecture seule) (`&portee=` si le nom existe dans plusieurs portées), `skills/corriger`, `skills/epingler`, `skills/archiver`, `skills/restaurer`, `skills/synchroniser`, `skills/detacher`, `skills/creer`, `skills/deplacer`, `skills/supprimer` (POST), `casquettes` (avec la base du fichier, ce qui empêche un retrait et les connecteurs déclarés), `casquettes/creer`, `…/corriger`, `…/retirer` (POST), `connecteurs` (`?casquette=` ; de quoi corriger chaque connecteur et les bases des deux fichiers), `connecteurs/creer`, `…/corriger`, `…/retirer` (POST), `alertes`, `activite` (`?n=` : les derniers commits du clone, 8 par défaut, 20 au plus ; auteur et sujet viennent du dépôt : valeur suspecte écartée, caractères de contrôle retirés). Lire n'écrit rien dans le clone.
- **Sans service** : au premier plan, Ctrl-C ou un signal d'arrêt le termine. Le serveur n'a pas d'autre état que son clone et se règle par variables d'environnement (`DOTFILES_COCKPIT_*`).
- **Interface** : TypeScript sans framework, sources dans `cockpit/ui/` du dépôt (style et composants : [Charte graphique](charte-graphique.md)), compilées par `dotfiles module add cockpit`. chezmoi ne déploie que `home/` (`.chezmoiroot`) : les sources sont donc lues dans le dépôt (`sourceDir`) à l'activation, puis le résultat est rangé hors du dépôt.
