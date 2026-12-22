# ADR 0005 — Cockpit : architecture, sécurité locale et découpage

- Statut : accepté
- Date : 2026-12-11
- Issues : #67, #88, #89, #90, #91, #92, #93
- Complète : [ADR 0003](0003-modules-brain-cockpit.md) (§ 1, 3, 4 et 5) ; demande le module brain

## Contexte

L'ADR 0003 (§ 5) fixe ce que fait le cockpit : consulter la mémoire, valider ou refuser les propositions de la revue, écrire un fait ou une skill, gérer la fraîcheur des skills, voir les connecteurs et les casquettes. Il fixe aussi ses limites : local d'abord, préparé pour passer en ligne, accès au contenu par git uniquement, aucun accès à l'état ni au trousseau d'un Mac.

Restent ouverts : la forme du code, la façon de lire le contenu, la sécurité d'un serveur local, la pile de l'interface et l'ordre de livraison. Cette ADR les tranche.

## Décision

### 1. Trois couches

```
Navigateur (interface TypeScript)
      │  HTTP JSON, /api/v1, 127.0.0.1
Serveur Python (bibliothèque standard)         dotfiles cockpit
      │
      ├─ Store : git, dans le clone propre du cockpit
      └─ Bibliothèque de contenu (§ 2) : règles des faits, des skills, du lint
```

- Le serveur est un **paquet** (`home/dot_local/lib/dotfiles/cockpit/` : `server`, `api`, `store`, `security`), pas un script de plus : `dotfiles-brain` en fait déjà plus de 1 700 lignes.
- `Store` est la seule porte vers git : lire, commiter, pousser, fusionner une branche, supprimer une branche distante.
- L'API est versionnée (`/api/v1`). Chaque écriture porte le SHA lu (`base`) : le serveur répond 409 si le fichier a changé depuis.

### 2. Une bibliothèque de contenu partagée avec brain

Le modèle de contenu en lecture sort de `dotfiles-brain` pour devenir un module Python (bibliothèque standard) de `home/dot_local/lib/dotfiles/` : lecture des en-têtes des faits et des skills, `lint`, `check`, `compile`. La CLI brain et le cockpit l'importent tous les deux.

- C'est un refactor pur : les commandes, leurs sorties et les fichiers produits ne changent pas. Les agents IA n'importent jamais ce code, ils appellent `dotfiles brain …` et lisent des fichiers ; leurs hooks (début et fin de session, avant compaction, usage des skills, pré-commit) sont donc inchangés.
- Garde-fous : la bibliothèque est déployée dans le même `chezmoi apply` que le script, cherchée par un chemin relatif à lui, et son import est protégé pour que les hooks ne cassent jamais une session (ils n'échouent déjà jamais). Un test compare les sorties des hooks et de `check --staged` avant et après.
- Les commandes de lecture acceptent `--repo PATH`, puisque le cockpit travaille dans son propre clone.
- Le cockpit peut aussi afficher l'état de la machine locale par `dotfiles brain status --json` (ADR 0003, § 4) ; cette information est absente en ligne.

Cette ADR modifie la phrase de l'ADR 0003 (§ 1) « le cockpit ne parle qu'au dépôt de contexte (git) et aux commandes `dotfiles brain … --json` » : il parle à git et à la bibliothèque de contenu. Le serveur doit pouvoir tourner sur Linux sans l'outillage d'un Mac.

### 3. Un clone propre au cockpit

Le cockpit travaille dans son propre clone (`~/.local/state/dotfiles/cockpit/context` en local), commite et pousse. Brain récupère les changements à sa synchronisation suivante. Aucune écriture ne peut croiser une session ou une revue en cours dans le clone de brain, et le mode en ligne fonctionne de la même façon.

### 4. Sécurité d'un serveur local

L'ADR 0003 prévoit l'authentification « désactivée sur `localhost` ». Elle est amendée : sans protection, n'importe quelle page web ouverte dans le navigateur pourrait parler au cockpit et valider des propositions (DNS rebinding, requêtes d'une autre origine).

- Écoute sur 127.0.0.1 seulement.
- Contrôle des en-têtes `Host` et `Origin` sur chaque requête.
- Un jeton propre à chaque lancement, passé dans l'URL ouverte puis exigé sur l'API.
- Politique CSP stricte ; aucun CORS.
- Le contenu du dépôt est **non fiable** (un fait peut arriver par `git pull`) : il est rendu en texte échappé, jamais en HTML.
- Avant tout commit : les contrôles de `brain check` (secrets, consignes cachées, Unicode invisible) et `lint`. La valeur trouvée n'est jamais affichée.
- Aucun accès au trousseau du Mac, comme dans l'ADR 0003. Son état, seulement en lecture et en local : le résumé que `dotfiles status` écrit déjà (`status.json`), réduit à des compteurs, à l'âge du calcul et au nom des jetons qui expirent (tranche 8, #225). Le cockpit ne lance aucune commande sur le Mac et n'y écrit rien ; lancé comme service, il n'en dit rien.

### 5. Lancement sans démon

En local, `dotfiles cockpit` tourne au premier plan, ouvre le navigateur, et Ctrl-C l'arrête. L'entrée « Ouvrir le cockpit » du menu SwiftBar le lance. Le serveur ne garde aucun état hors de son clone et prend sa configuration par fichier ou variables d'environnement : il peut donc tourner tel quel comme service plus tard. Seule différence prévue : un service rafraîchirait le clone à intervalle régulier, alors qu'en local on le fait à l'ouverture et sur demande.

### 6. Interface

- TypeScript sans framework, compilé par esbuild. Une seule dépendance de développement, un fichier verrou, `npm ci --ignore-scripts`.
- Sources dans `cockpit/ui/` à la racine du dépôt, compilées à `dotfiles module add cockpit` (Node vient déjà de mise) ; le résultat est déployé hors du dépôt. À vérifier dès la première tranche : comment chezmoi expose les fichiers situés hors de `home/`.
- Tests : `tsc --noEmit` ; l'API et l'interface (vrai navigateur) sont testées par des parcours dans `tests/run.sh`, avec un faux dépôt git ([ADR 0008](0008-strategie-de-tests.md)).
- Écrans (maquettes validées le 11/12/2026) : **À relire** (liste des propositions, diff avec une phrase de résumé par fichier, Refuser, Éditer avant d'accepter, Accepter), **Mémoire** (tableau, jauges du budget de 4 000 caractères par casquette, tiroir d'édition), **Skills** (fraîcheur, usage, épingler, archiver), **États limites**. Connecteurs et casquettes étaient en lecture seule dans un premier temps ; ils s'ajoutent, se corrigent et se retirent depuis le 15/12/2026 (#132, voir Mise en œuvre, tranche 6). Le filtre de casquette est global et visible sur tous les écrans. La couleur ne porte jamais seule le sens : chaque casquette a un pictogramme et chaque voyant un texte.
- États limites prévus dès le départ : conflit de synchronisation, enregistrement refusé parce que `main` a avancé, hors ligne en lecture seule, rien à relire, budget dépassé, contrôle refusé.

### 7. Écritures

- Action de l'utilisateur : commit direct sur `main` ; si le push est rejeté, un `pull --rebase` puis un seul nouvel essai, sinon l'erreur s'affiche et le texte est gardé à l'écran.
- Accepter une proposition : fusion de la branche `revue/…` dans `main` par git, puis push (GitHub marque la pull request comme fusionnée). Refuser : suppression de la branche distante, ce qui ferme la pull request.
- Notes de `inbox/` : classées dans une casquette, ou supprimées.

### 9. Branches `ingest/…` (amendement du 16/12/2026, #169)

Quand un agent range une fiche projet avec la skill `ingest` (ADR 0001 § 4 : un agent passe par une branche et une pull request), la branche n'est pas une branche de revue : la skill ne fixait aucun nom, et `projets/` est hors du périmètre de la revue. Le cockpit ne la voyait pas.

- **Nom** : `ingest/<sujet>`. La skill `ingest` (dépôt de contexte, `references/rangement.md`) le dit à l'agent.
- **Même circuit que la revue** : le cockpit et `dotfiles brain merge` listent `revue/…` et `ingest/…` ; mêmes contrôles (secrets, consignes cachées, Unicode invisible, `lint`), même fusion `--no-ff`, même refus (suppression de la branche distante).
- **Périmètre** : celui de la revue, plus `projets/<nom>.md` (une fiche à plat) **pour les branches `ingest/…` seulement**. La revue de fin de session ne peut toujours pas écrire dans `projets/` ; un sous-dossier de `projets/` reste à relire à la main.
- **Écartées** : élargir le périmètre de la revue à `projets/` (une revue automatique écrirait dans les fiches sans l'avoir demandé) ; garder la PR hors du cockpit (aucun contrôle, relecture oubliée).

### 8. Ordre de livraison

| Étape | Issue | Contenu |
|---|---|---|
| 0 | #88 | Bibliothèque de contenu partagée (prérequis, refactor de brain) |
| 1 | #89 | Squelette, sécurité de base, lancement, clone propre |
| 2 | #90 | Lecture : mémoire, skills, casquettes, connecteurs |
| 3 | #91 | Propositions de la revue et inbox |
| 4 | #92 | Écrire un fait ou une skill |
| 5 | #93 | Fraîcheur des skills |

Chaque étape est livrable seule. #67 reste l'issue parente. Les étapes 3, 4 et 5 dépendent de la 2 et sont indépendantes entre elles.

## Conséquences

- Brain change de structure interne sans changer pour l'utilisateur ni pour les agents ; ce refactor est le seul risque de régression, d'où ses tests avant et après.
- Une seule implémentation des règles du contenu : un bug de `lint` ou de `check` se corrige à un seul endroit pour la CLI et le cockpit.
- Le cockpit exige Node à l'installation du module (pour compiler l'interface), jamais à l'exécution.
- L'authentification locale par jeton ajoute un détail au lancement (l'URL porte le jeton) et protège d'une attaque réelle.

## Alternatives écartées

- **Appeler la CLI `dotfiles brain … --json` pour lire le contenu** : deux portes vers le contenu (git et la CLI), et un cockpit en ligne devrait embarquer l'outil brain d'un Mac. Écartée au profit de la bibliothèque partagée.
- **Écrire dans le clone de brain** : plus simple, mais les écritures croiseraient la synchronisation et la revue.
- **Aucune protection en local** : ce que l'ADR 0003 prévoyait ; écartée à cause du DNS rebinding et des requêtes d'une autre origine.
- **Un framework d'interface (Preact…)** : plus confortable, mais une dépendance de plus dans le navigateur pour cinq écrans.
- **Committer l'interface compilée** : installation plus simple, mais des diffs et des revues pollués.
- **Un démon permanent sur le Mac** : inutile en local ; le mode service reste possible plus tard sans changement de code.

## Mise en œuvre

### Tranche 1 (#89)

- **Où chezmoi met `cockpit/ui/`** : nulle part. `.chezmoiroot` fait de `home/` la seule racine déployée ; `cockpit/ui/` reste dans le dépôt (`sourceDir`), que `dotfiles` connaît déjà. `dotfiles module add cockpit` en copie les sources dans un dossier temporaire, compile (`npm ci --ignore-scripts`, puis esbuild) et range le résultat dans `~/.local/share/dotfiles/cockpit/ui`, hors du dépôt. Une empreinte de l'arbre git `cockpit/ui` est gardée à côté : `dotfiles cockpit` signale une interface périmée.
- **Jeton** : dans le fragment de l'adresse (`#token=…`), pas dans la requête : le serveur, les journaux et l'en-tête `Referer` ne le voient jamais. L'interface le garde en mémoire et dans `sessionStorage`, puis efface l'adresse. L'API ne l'accepte que dans l'en-tête `Authorization`. La page et ses fichiers statiques (sans donnée) ne le demandent pas, mais passent le contrôle de `Host`.
- **Identité et identifiants git** : le clone est hors du dossier du compte, où `includeIf` et l'assistant d'identifiants ne le reconnaissent pas. `dotfiles cockpit` passe donc à git, par `-c`, le fichier de config du compte de brain et un assistant d'identifiants lancé depuis le dossier de ce compte.
- **Dépendances de développement** : esbuild seul. `tsc` ne fait pas partie du projet (le verrou n'en contient pas) ; les tests unitaires lancent les fichiers TypeScript directement avec Node.
- **Reste à faire hors tranche** : le fichier verrou `cockpit/ui/package-lock.json` est à générer avec accès au registre npm, puis à commiter.

### Tranche 2 (#90)

- **Règles partagées, pas copiées** : la fraîcheur des skills (14 et 30 jours), la lecture de l'usage, `casquettes.toml` et `connecteurs.toml` vivent dans `contexte.py`, que brain (curateur) et le cockpit utilisent. `compile_all` et `lint` ont une option `write=False` : le cockpit calcule jauges et alertes sans rien écrire dans son clone (ni `MEMOIRE.md`, ni `INDEX.md`).
- **TOML sur Python 3.9** : `tomllib` n'existe qu'à partir de 3.11. La bibliothèque lit d'abord avec lui, sinon avec un lecteur du sous-ensemble utilisé par les fichiers du dépôt (tables, chaînes, tableaux, tables en ligne) ; un test vérifie qu'ils donnent le même résultat.
- **Contenu non fiable** : l'API rend le texte tel quel, l'interface l'insère par `textContent` seulement. Un fait suspect est masqué côté serveur, avant même d'arriver au navigateur.
- **Filtre de casquette** : `casquette=pro` renvoie les faits de `pro` et de `commun` (chargés ensemble en session), et la seule jauge de `pro`.
- **Limite** : l'usage des skills vient des fichiers `.usage/` du dépôt, versés par la revue ; l'usage récent d'un Mac, pas encore versé, n'y figure pas.

### Tranche 3 (#91)

- **Lecture des propositions** : dans les objets git (jamais en suivant un fichier du disque). Un lien symbolique ou un sous-module est refusé. La phrase de résumé est calculée (en-tête `resume`, sinon première ligne), sans appel à un modèle.
- **Périmètre** : `REVIEW_ALLOWED` et `MERGE_ALLOWED` passent dans `contexte.py` ; le cockpit et `dotfiles brain merge` acceptent les mêmes chemins.
- **Lint avant commit** : seules les erreurs **nouvelles** bloquent, pour qu'un dépôt déjà en erreur reste utilisable.
- **Push rejeté** : au lieu d'un `pull --rebase` (§ 7), qui aplatirait la fusion, l'écriture est annulée puis rejouée une fois sur le dépôt à jour, contrôles compris.
- **SHA lu** : celui de la branche (accepter, refuser) ou du contenu de la note (classer, supprimer). La suppression d'une branche utilise `--force-with-lease`.
- **Éditer avant d'accepter** : seulement un fichier de la branche que `main` n'a pas changé depuis ; le texte corrigé fait partie du commit de fusion.


### Tranche 4 (#92)

- **SHA lu** : celui du fichier corrigé (blob). Une écriture ailleurs dans le dépôt ne bloque pas ; une écriture sur ce fichier donne 409.
- **Push rejeté** : comme à la tranche 3, l'écriture est annulée puis rejouée une fois sur le dépôt à jour (contrôles et SHA revérifiés), à la place du `pull --rebase` du § 7 : même effet pour un commit simple.
- **Budget** : une écriture qui fait dépasser le budget d'une casquette est refusée ; sur une casquette déjà en dépassement, les corrections restent possibles (seules les erreurs nouvelles bloquent).
- **Archiver un fait** : déplacé dans `archives/memoire/<casquette>/`, jamais supprimé.
- **Interface** : maquettes A2. « États limites » n'est pas un écran : chaque état s'affiche là où il se produit. IBM Plex n'est utilisé que s'il est installé sur la machine (la CSP interdit de le charger). Épingler, archiver une skill et le compte d'usages arrivent avec #93.

### Tranche 5 (#93)

- **Épingle** : écrite dans `metadata.epingle` du `SKILL.md` (format Agent Skills) ; désépingler retire la ligne. Une skill désépinglée et inutilisée depuis 30 jours redevient aussitôt « à archiver ».
- **Archiver à la main** : commit direct sur `main` (le curateur, lui, passe par une branche de revue). Une skill épinglée est refusée : la désépingler d'abord. Un défaut de `lint` déjà présent dans la skill la suit sans bloquer ; un lien vers elle depuis le reste du dépôt bloque.
- **Restaurer** : la skill revient là où les agents la chargent, donc tous ses fichiers sont recontrôlés (secrets, consignes cachées, Unicode, `lint`) ; un lien ou un binaire est refusé, comme une skill du même nom déjà présente. La date ajoutée à un homonyme archivé est retirée.
- **Fraîcheur après restauration** : l'âge repart de la restauration (second ajout de `SKILL.md` dans l'historique), sinon le curateur réarchiverait la skill aussitôt. La règle est dans `contexte.py`, donc commune au curateur et au cockpit.
- **Usages sur 30 jours** : comptés dans les fichiers `.usage/` du dépôt, avec la même limite qu'à la tranche 2.

### Tranche 6 (#132)

- **Casquettes et connecteurs modifiables** (ADR 0003 § 5) : créer, corriger (comptes, passerelle, connecteurs listés) et retirer une casquette ; ajouter, corriger et retirer un connecteur. Écriture dans le dépôt de contexte seulement, jamais dans l'état ni le trousseau d'un Mac : une casquette créée n'a ni trousseau ni compte tant que rien ne s'applique sur un Mac, et l'écran le dit.
- **Édition ligne à ligne** de `casquettes.toml` et `acces/connecteurs.toml` (`cockpit/declarations.py`), comme `dotfiles casquette` : les commentaires et l'ordre écrits à la main sont gardés. Le texte produit est relu par l'analyseur TOML de `contexte.py` et doit dire exactement ce qui a été demandé, sinon rien n'est enregistré. Un fichier à sous-tables `[mcp.…]` se modifie à la main.
- **Mêmes règles que les écritures de la tranche 4** : SHA du fichier lu (409 sinon), contrôles de sécurité, `lint`, commit direct, rejeu unique après un push refusé.
- **Règles de génération respectées** : nom de connecteur et de casquette, portée (`local` demande une commande, `distant` une adresse sans identifiants, `compte` rien), secret nommé `mcp-<casquette>-<connecteur>…` (les règles de `common.sh`, § 4 de l'ADR 0004). Un compte n'appartient qu'à une casquette, la passerelle est l'un de ses comptes, une casquette ne cite que des connecteurs déclarés.
- **Secrets** : des noms seulement. Une valeur d'un connecteur que le contrôle écarte (secret probable, identifiants dans l'adresse) n'est jamais renvoyée : le connecteur n'est alors pas modifiable ici.
- **Retirer une casquette : seulement si elle est vide** (aucun compte, connecteur listé ou rattaché, fait, skill ni fiche du vault, archivés compris) : la restriction demandée au cadrage de #132. Seule sa déclaration disparaît.
- **Retirer un connecteur** retire aussi son nom des casquettes qui le citent, dans le même commit (cas de #116).

### Tranche 7 (#169)

- **Branches `ingest/…`** : listées et acceptables comme les branches de revue (§ 9). `contexte.branch_path_ok(branche, chemin, casquettes)` ajoute `projets/<nom>.md` au périmètre d'une branche `ingest/…` ; le cockpit (`propositions._file`) et `dotfiles brain merge` l'utilisent.
- **Interface** : le titre de la colonne devient « Branches à relire » ; le nom complet de la branche (`revue/…` ou `ingest/…`) dit d'où elle vient.
- **Reste** : la consigne de nommage dans la skill `ingest` du dépôt de contexte, et une vérification sur le Mac (une PR du dépôt de contexte gardée pour ce test).

### Tranche 8 (#225)

- **Tuile « Mac »** de l'accueil : niveau de l'état (rien à faire, à regarder, à traiter), âge du calcul, outils absents ou hors catalogue, réglages qui s'écartent, jetons qui expirent, mises à jour de paquets et de dotfiles, rappel d'export. Elle renvoie à `dotfiles status` et `dotfiles clean`, sans bouton : agir sur le Mac reste au terminal.
- **API** `GET /api/v1/mac` : lit `status.json` (`DOTFILES_STATE_DIR` ou `~/.local/state/dotfiles`). Pas de chemin, de diff ni de liste de paquets ; un fichier absent ou illisible donne `disponible: false`, jamais une erreur. Mode service : `disponible: false`.
