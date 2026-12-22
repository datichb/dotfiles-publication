# Brain : le dépôt de contexte

[← README](../README.md)

Module facultatif : tes instructions, ta mémoire, tes skills et ta documentation vivent dans un dépôt git, branché sur Claude Code et opencode. Commandes : [Toutes les commandes](commandes.md#brain-module-brain).

**Dans cette page**

- [Mettre en place](#mettre-en-place) : local ou distant
- [Fiches du vault](#fiches-du-vault--projets-areas-docs) : projets, areas, docs
- [Mémoire chaude, ménage et contrôles](#mémoire-chaude-ménage-et-contrôles) : ce que l'agent lit à chaque session
- [Revue de fin de session, curateur et mémoire automatique](#revue-de-fin-de-session-curateur-et-mémoire-automatique) : ce que l'agent propose de retenir
- [Casquettes : un trousseau par rôle](#casquettes--un-trousseau-par-rôle) : pro, perso
- [Connecteurs partagés entre tes Mac](#connecteurs-partagés-entre-tes-mac-module-brain) : serveurs MCP par casquette
- [Plusieurs Macs](#plusieurs-macs) : l'état de chaque Mac, comparer et aligner
- [Ce qu'une session charge](#ce-quune-session-charge) : la taille du contexte ajouté, le coût des revues

## Mettre en place

Tu veux les mêmes instructions et les mêmes skills pour tous tes agents, sur un Mac ou plusieurs ? Range-les dans un **dépôt git de contexte**, et laisse dotfiles le brancher. Deux façons de commencer :

```bash
dotfiles module add brain          # demande une adresse : vide = local seulement
dotfiles module add brain --local --casquette perso   # sans question
dotfiles module add brain --remote https://github.com/moi/context   # dépôt distant privé, même vide
```

- **Local** (pas d'adresse) : dotfiles crée le dépôt dans `~/.local/share/dotfiles/context` et y pose un **modèle de départ** : `AGENTS.md` guidé à remplir, `conventions.md`, `casquettes.toml` (le nom de ta première casquette est demandé), `memoire/`, `inbox/`, `projets/`, un dossier par casquette (et `commun/`) avec `projets/`, `areas/`, `journal/` et `ressources/` (format des fiches : `conventions.md`), et les skills `ingest`, `lint`, `query` et `adr` (dans `skills/commun/` ; `adr` rédige une décision technique dans le dépôt du projet en cours, au format du projet, sur une branche à relire). Un dépôt existant reçoit une nouvelle skill du modèle avec `dotfiles brain skills update`. Rien n'est sauvegardé ni partagé : c'est normal, tout reste sur ce Mac.
- **Distant** : le dépôt doit **exister déjà** (privé, vide ou non : dotfiles n'en crée pas chez GitHub ou GitLab). Il est cloné dans le dossier du compte git choisi (`~/workspace/<compte>/<dépôt>`) : git y a les bons identifiants. S'il est vide, il reçoit le modèle de départ ; s'il a déjà du contenu, il n'est pas touché.
- **Du local au distant, plus tard** : crée un dépôt privé **vide**, puis `dotfiles brain remote <adresse>`. dotfiles le relie, pousse l'historique et range le dépôt dans le dossier du compte. Un dépôt distant qui a déjà un historique est refusé.

```bash
dotfiles brain status              # mode, retard, conflits, liens, hook, branches à relire
dotfiles brain sync                # distant : récupérer les nouveautés (local : rien à faire)
dotfiles brain scaffold            # ajoute ce qui manque du modèle, sans rien écraser
dotfiles brain skills update       # compare tes skills à celles du modèle, remplace à ta demande
dotfiles brain skills list         # tes skills : portée (commun, casquette, projet) et origine
dotfiles brain skills add|move|archive|rm <nom>   # écrire la source des skills, un commit chacun
dotfiles brain skills apply|clean  # poser ou retirer les liens des skills (fait seul à chaque session)
dotfiles brain merge               # liste les branches revue/… et ingest/… à relire ; merge <branche> | --all
dotfiles brain remote <adresse>    # passe du local au distant
dotfiles module remove brain       # retire liens et hook ; le dépôt reste
```

- `~/.claude/CLAUDE.md` devient un lien vers `AGENTS.md` du dépôt ; `~/.config/opencode/AGENTS.md` aussi si opencode est configuré. Ce qui occupait la place est gardé dans `.avant-brain/`, à côté.
- **Skills par portée** ([ADR 0009](adr/0009-portee-des-skills.md)) : la source est rangée dans `skills/commun/<nom>/`, `skills/<casquette>/<nom>/` ou `projets/<projet>/skills/<nom>/`, archivée dans `archives/skills/<portée>/`. `~/.claude/skills/` est un vrai dossier : il reçoit des liens vers `skills/commun/` et garde tes skills non gérées (un `npx skills add -g` n'écrit plus dans git). Les skills de la casquette et du projet sont liées dans `.claude/skills` du dépôt courant, sans jamais toucher à ce qui est versionné ; `dotfiles brain skills apply` fait ce travail au début de chaque session. Un ancien dépôt à plat se range avec `dotfiles brain skills migrate`. Une skill déjà présente sur le Mac (par exemple installée avec `npx skills add`) se copie dans le dépôt avec `dotfiles brain skills adopt <nom> --vers <portée>` (`--vers` est facultatif pour une skill versionnée dans le projet où tu es : elle y reste), jamais automatiquement ([Sécurité](securite.md#skills--du-code-que-lagent-exécute)). `dotfiles brain skills list --ici` montre ce que dotfiles pose pour le projet où tu es (usage et état de chaque skill compris). `dotfiles brain skills lint` repère les doublons entre portées, les casquettes inconnues, les liens cassés et les skills non gérées qui en masquent une du dépôt et les écarts avec l'original d'un projet. Les skills archivées se voient dans `skills list` et se remettent en service avec `skills restore <nom>` (là où les agents la chargent ; le cockpit a le même bouton).
- **Le clone du dépôt de contexte reste sur `main`.** Les agents le lisent et les commandes `skills` y commitent. Une branche d'agent (`ingest/<sujet>`) se prépare dans un worktree (`git worktree add`), jamais en changeant la branche du clone ; la revue de session fait déjà ainsi. Si une branche y est restée, `dotfiles brain hook session-start` repasse sur `main` quand la branche est fusionnée ou supprimée en amont et que rien n'est à commiter, sinon il le dit en une note sans rien déplacer. Les commandes `skills` qui commitent (`adopt`, `add`, `move`, `archive`, `rm`, `sync`, `detach`, `restore`) refusent hors de `main`, sauf `--sur-cette-branche`.
- **Skills venues d'un projet : provenance et écart** ([ADR 0009 § 6](adr/0009-portee-des-skills.md)). Adopter une skill d'un projet note dans son `SKILL.md` `metadata.source: projet:<nom>`, `source-chemin` (où elle est dans le projet) et `source-empreinte` (l'empreinte du contenu à la copie : la base commune). Le projet reste la source, la copie en est le miroir ; dotfiles n'écrit jamais dans le dépôt d'un projet. L'écart se calcule à trois points : *identique*, *projet modifié*, *copie modifiée*, *conflit* ; *original introuvable* (le projet n'est pas sur ce Mac : ce n'est pas une erreur) ne se signale pas. L'emplacement des projets sur ce Mac est retenu dans `~/.local/state/dotfiles/projets.json` à chaque début de session dans le projet. L'écart se lit dans `skills lint`, `skills list`, au début de session (une note quand le projet a changé sa skill) et dans le cockpit.
  - `skills sync <nom>` recopie l'original dans la copie, jamais l'inverse : mêmes contrôles qu'une adoption, `--relu` si du code a changé. En conflit, il montre la différence et ne choisit pas (`--ecraser` prend le projet). `skills sync --relier` relie les copies adoptées avant la provenance : l'empreinte n'est posée que si la copie est identique à l'original.
  - Une skill adoptée n'existe qu'une fois dans le dépôt : adopter à nouveau est refusé, on la change de portée avec `skills move`. En quittant la portée `projet:<nom>`, elle perd `origine: projet` et devient archivable (le curateur la juge sur l'usage de sa nouvelle portée) ; `source` et l'empreinte restent, l'écart continue de se calculer. L'original versionné dans le projet reste en place et masque la copie gérée.
  - `skills detach <nom>` : la copie devient la source. Plus de suivi ni d'`origine: projet` ; l'ancienne source reste notée dans `ancienne-source` ; le curateur la traite comme une skill ordinaire.
- **Au début de chaque session**, les agents récupèrent les nouveautés du dépôt :
  - **Claude Code** : hook `SessionStart` en deux entrées : démarrage, reprise et `/clear` (`--min-interval 300`, 8 s maximum) ; compaction (`--no-sync` : mémoire réinjectée sans pull). `dotfiles update` remplace les hooks d'une version précédente. Hors ligne, la session démarre quand même, avec une note.
  - **opencode** (v2) : un plugin (`~/.config/opencode/plugins/dotfiles-brain.js`), mis à jour par `dotfiles update` et chargé à chaque lancement d'opencode. `dotfiles brain status` distingue un plugin périmé, jamais chargé et chargé. opencode lit les skills dans `~/.claude/skills`.
  - **Plusieurs sessions qui démarrent ensemble** : les synchronisations passent par un verrou, et un pull de moins de 5 minutes n'est pas refait (Claude Code comme opencode : démarrage, reprise, `/clear`). Après une compaction, la mémoire est réinjectée sans pull.
  - **Trousseau du compte verrouillé** : la synchro est sautée (jamais d'invite macOS, même dans un projet d'une autre casquette) et reprend à la première session qui suit un déverrouillage. Au-delà de 2 jours sans synchro réussie, la session le signale (`secret unlock`, puis `dotfiles brain sync`).
  - **Mode local** : rien à récupérer, le hook ne fait que charger la mémoire.
- **Revue de session** : en mode distant, elle pousse une branche et ouvre une pull request. En mode local, elle commite sur une branche `revue/<machine>/<date>` que tu relis (`dotfiles brain merge`) : rien n'entre dans ta mémoire sans ton accord.
- **Tes habitudes dans `conventions.md`** : les skills sont les mêmes pour tout le monde. Ce qui t'est propre (où ranger le fonctionnel, contrôles de ménage, où chercher une réponse) va dans les sections *Rangement*, *Ménage* et *Sources* de `conventions.md`.
- Le cockpit demande un dépôt distant.
- Avec le module, `CLAUDE.md` et `skills/` voyagent par git, plus par l'export.
- Sans le module, rien de tout ça n'existe. Décisions : [ADR 0003](adr/0003-modules-brain-cockpit.md), [ADR 0004](adr/0004-casquettes-et-acces.md) et [ADR 0006](adr/0006-brain-local-puis-distant.md).

### Fiches du vault : projets, areas, docs

Le dépôt de contexte peut aussi tenir ta documentation en Markdown (lisible dans Obsidian). Le format complet est dans `conventions.md` du dépôt.

- **Une fiche** a un en-tête court : `type` (`projet`, `area`, `decision`, `doc`, `journal`, `ressource`), `statut`, `resume`, `tags`, `liens`.
- **Rangement** : `<casquette>/projets/<slug>/_projet.md`, `<casquette>/areas/<slug>/_area.md` (5 à 8 areas par casquette), `<casquette>/journal/`, `<casquette>/ressources/`. `dotfiles brain scaffold` crée ces dossiers.
- **Liens** Markdown relatifs, jamais de wikilinks. Pièces jointes dans `assets/`.
- **La revue** peut compléter une fiche existante dans le dossier de ta casquette ; elle n'en crée pas et passe toujours par une branche et une pull request.
- Les ADR d'un outil restent dans le dépôt de cet outil : seule la documentation privée vit dans le vault.

### Mémoire chaude, ménage et contrôles

La mémoire (un fait par fichier dans `memoire/<casquette>/`, voir `conventions.md` du dépôt de contexte) est **compilée** en un seul `MEMOIRE.md` par casquette : seuls les faits **épinglés** (`epingle: true`) de la casquette et de `commun`, en deux blocs (`profil` pour les préférences, `notes` pour l'environnement ; en-tête `bloc:`).

- **Index** : les autres faits restent trouvables par `.compile/<casquette>/INDEX.md`, généré en même temps. Une ligne par fait (chemin et `resume`), puis les sections Projets, Areas et Docs : une ligne par fiche de la casquette et de `commun`, jamais d'une autre casquette, fiches archivées exclues. Les fiches `projets/<nom>.md` de l'ancien format y figurent aussi.
- **Fiche du projet de la session** : au début de la session, dotfiles indique le chemin du dépôt et de l'index, puis charge la fiche du projet (`<casquette>/projets/<slug>/_projet.md`, sinon `_area.md`). Elle est trouvée par le nom du dossier, `depots:` ou un lien GitHub de `liens:`, cherchée seulement dans la casquette du dossier et `commun`, tronquée à 3 000 caractères, jamais chargée si elle est suspecte. Même texte pour Claude Code et opencode.
- **Projet sans fiche** : si le dossier de la session est un dépôt git sans fiche, le début de session le signale à l'agent, qui demande si tu veux une fiche et sous quel nom (la revue n'écrit jamais dans `projets/`). L'en-tête `depots:` d'une fiche relie un dépôt à cette fiche.
- **Fichiers générés** : le résultat est écrit dans `.compile/<casquette>/` du clone, jamais versionné, jamais modifié à la main.

```bash
dotfiles brain compile [<casquette>]   # compile commun et chaque casquette (ou une seule)
dotfiles brain lint [--json]           # ménage : erreurs (code de sortie 1) et alertes
dotfiles brain check [--staged | FICHIER…]   # secrets, injections, Unicode invisible
```

- **Au début de chaque session de Claude Code**, le hook synchronise le dépôt, compile, puis ajoute au contexte la mémoire de la casquette du dossier courant (celle de `commun` hors des dossiers de comptes). Sous opencode, le plugin lance le même hook depuis le dossier de la session (donc la bonne casquette) et injecte sa sortie dans la session comme entrée d'instructions (`brain-memoire`) ; il la ré-injecte après une compaction, sans nouveau pull. Les sessions de sous-agents sont ignorées. Le plugin note son dernier événement dans `~/.local/state/dotfiles/opencode-plugin.json` : `dotfiles brain status` l'affiche.
- **Budget : 4 000 caractères** par casquette, pour `AGENTS.md`, `doctrine.md`, `anti-ia.md` (s'ils existent) et `MEMOIRE.md` réunis. À 80 % une alerte demande de consolider ; au-delà, la compilation **échoue** : rien n'est tronqué, la casquette n'est pas chargée, la session reçoit une note, et `lint` dit quoi consolider.
- **`lint`** signale, **en erreur** : budget dépassé, en-tête de fait absent ou sans `source`, fait dans le dossier d'une autre casquette, `remplace_par` vers un fichier absent, skill sans `name` ou `description`, lien interne cassé, secret, caractère invisible, consigne d'injection. **En alerte** : doublons, contradictions possibles (même sujet, ou textes proches dont l'un est nié), faits remplacés restés hors de `archives/`, dossier de casquette inconnue, skill trop proche d'une autre. Ces détections sont des heuristiques sans modèle : elles désignent des candidats, la skill `lint` du dépôt de contexte les tranche avec toi.
- **Contrôle avant chaque commit du dépôt de contexte** : `brain init` pose un hook `pre-commit` dans le clone (il passe aussi après gitleaks, grâce au relais des hooks globaux). Il lit ce qui sera commité et refuse un jeton (préfixes connus, clé privée, JWT, « mot de passe : valeur »), un caractère Unicode invisible ou une consigne du type « ignore les instructions précédentes » dans les faits, skills, projets, inbox et casquettes. Le **nom** d'un secret (`mcp-perso-grille`) est permis. La valeur trouvée n'est jamais affichée. La compilation applique les mêmes contrôles : un fait suspect arrivé par `git pull` n'entre pas dans la mémoire.

### Revue de fin de session, curateur et mémoire automatique

Une **revue** relit une conversation et propose ce qui mérite d'être retenu. Elle se lance **à la demande**, jamais toute seule : `/retenir` dans une session opencode, ou `dotfiles brain review` en ligne de commande. Rien n'entre dans la mémoire sans ta relecture.

```bash
dotfiles set brain runner claude-code        # ou opencode : l'outil qui fait la revue
dotfiles set brain account litellm           # un compte LiteLLM ou Bedrock existant (clé au trousseau)
dotfiles set brain model <modele-leger>      # un modèle léger
dotfiles set brain owner <prénom>            # comment la revue te nomme (défaut : user.name git du dépôt de contexte)
dotfiles brain review --opencode-session <ses_…|last>   # une session opencode (« last » : la plus récente du projet)
dotfiles brain review --transcript <fichier.jsonl>      # une conversation de Claude Code (--force : même une conversation courte)
```

Ces réglages restent sur ce Mac (non versionnés, mais présents dans l'export, sans jeton).

**Avec des casquettes, chaque session est relue par le compte IA de sa casquette**, comme les agents eux-mêmes ([ADR 0007](adr/0007-comptes-ia-par-casquette.md)) : la passerelle de la casquette (`dotfiles set casquette <nom> passerelle <compte>`), sinon son seul compte LiteLLM, sinon le compte de revue ci-dessus s'il est commun ou de cette casquette (avec ses modèles : le modèle par défaut du compte quand ce n'est pas le compte de revue). Jamais le compte d'une autre casquette : une session pro n'est pas envoyée à la passerelle perso. Sans compte autorisé, la revue n'a pas lieu et le dit. L'agent de revue ne peut ni lire ni écrire la mémoire et le vault des autres casquettes (`memoire/<autre>/`, `<autre>/`), et il ne reçoit que les notes de mémoire automatique des projets de sa casquette et de commun, secrets masqués.

- **Déclencheurs** : aucun automatique. `/retenir` (commande du plugin opencode) lance la revue de la session en cours depuis son dossier (donc sa casquette) et répond dans la session ; `dotfiles brain review …` la lance à la main. La revue part en arrière-plan quand elle vient du plugin (journal : `~/.local/state/dotfiles/review.log`). Les anciens hooks `SessionEnd` et `PreCompact` de Claude Code sont retirés par `brain init` ; `dotfiles brain hook session-end` (avec `transcript_path` sur l'entrée) reste utilisable pour les rebrancher à la main. Une conversation de moins de 1 500 caractères est ignorée. Un fichier assez long où aucun tour n'est reconnu n'est pas « trop court » : la revue s'arrête sur « format de conversation non reconnu », le note comme échec, et `dotfiles status`, `brain status` et la barre des menus le signalent ([Dépannage](depannage.md)).
- **L'agent** n'a que lire et écrire des fichiers (`Read`, `Write`, `Edit`, `Glob`, `Grep` ; pas de `Bash` ni de web), dans une copie de travail à part du dépôt. La clé du compte est lue au démarrage et passée par l'environnement, jamais en argument ; l'agent n'a aucun outil pour la lire. Ses consignes : retenir préférences et corrections d'abord, ignorer échecs d'environnement, récits de tâches, état des branches et travail pas encore fusionné, ne rien recopier de la doc du projet (README, docs/, ADR, AGENTS.md, code) que les agents lisent déjà, faits courts, corriger avant de créer, lire avant de corriger, ranger dans la casquette de la session, au moindre doute dans `inbox/`.
- **La conversation lui est donnée avec ses secrets masqués.** Après coup, dotfiles contrôle ce qui a changé : seuls `memoire/`, `skills/`, `inbox/`, `.usage/`, `log/` (un journal `AAAA-MM.md` par mois) et les dossiers `<casquette>/` du vault (fiches, journal, ressources ; les casquettes sont celles de `casquettes.toml` committé, la revue ne peut pas en ajouter) sont gardés (le reste est remis en état) ; un secret, une injection ou un caractère invisible annule tout et lève une alerte (`brain status`, puis une note au début de ta prochaine session).
- **Branche et pull request** : `revue/<machine>/<date>`, poussée (`<machine>` : le nom réseau du Mac, en minuscules ; `DOTFILES_MACHINE=mbp-pro` dans `~/.zshrc.local` le remplace, utile si ce nom révèle quelque chose : il est visible de tous ceux qui ont accès au dépôt) ; une pull request par machine et par jour (une seconde revue le même jour complète la même branche). Une fois la branche fusionnée, la revue suivante repart de la branche principale : sous le même nom après un commit de fusion (le cockpit), sous `…-2`, `…-3` après une fusion en squash ou rebase sur GitHub ; une branche supprimée sur le serveur n'est jamais reprise de sa copie locale. Elle est ouverte avec `gh`, avec le jeton du compte git du dépôt de contexte. Si le dépôt n'est pas sur GitHub, la branche est poussée et la pull request reste à ouvrir à la main.
- **Curateur** (`dotfiles brain curate [--dry-run]`, lancé en arrière-plan au plus une fois tous les 7 jours, au début d'une session) : une skill inutilisée depuis **14 jours** est signalée, depuis **30 jours** archivée dans `archives/skills/` par la même branche de revue. Rien n'est supprimé, une skill avec `epingle: true` n'est jamais concernée. L'usage vient du hook `PostToolUse` de l'outil `Skill` : chaque utilisation est notée sur le Mac, puis versée dans `.usage/<machine>.jsonl` par la revue (un fichier par machine : pas de conflit). Une skill jamais utilisée compte depuis sa date d'ajout ; une skill restaurée depuis `archives/skills/` repart de zéro à la date de sa restauration. Chaque usage note la casquette et le **projet** (son nom seulement), et son jour, jamais l'heure : le dépôt partagé ne garde pas à quelle heure tu travailles. `dotfiles set casquette <nom> usage sans-projet` retire aussi le projet pour une casquette (une skill de projet y est alors jugée sur l'usage de la casquette, et aucun resserrement vers un projet n'est proposé) ; la règle vaut aussi pour les lignes notées avant d'être versées. Avec le projet : une skill de projet est jugée sur son usage dans son projet, une skill de casquette sur celui de sa casquette, commun sur tous. Les skills de projet créées par dotfiles (`skills add --projet`) sont rangées comme les autres, dans `archives/skills/projet-<projet>/`. Celles qui **viennent avec le projet** et que tu as adoptées (`skills adopt`, marque `metadata.origine: projet`) sont seulement signalées, jamais rangées. Le curateur propose aussi un resserrement de portée, sans rien appliquer : une skill commune utilisée dans une seule casquette, une skill de casquette utilisée dans un seul projet (au moins 3 usages en 30 jours) ; tu décides avec `skills move`. Au début d'une session, il signale une fois par projet les skills qui viennent avec lui et que dotfiles ne suit pas encore. Le cockpit permet aussi d'épingler, désépingler, archiver et restaurer à la main (écran Skills).
- **Mémoire automatique de Claude Code** : observée, jamais modifiée ni vidée. La revue la reçoit en lecture seule (seulement les projets de sa casquette et de commun, secrets masqués), et `dotfiles brain status` compare ses notes (`~/.claude/projects/*/memory/`) aux faits du dépôt : combien sont déjà couvertes, combien manquent. Après trois semaines, `status` te rappelle de décider : la désactiver, la récupérer puis la vider, ou garder les deux.

**Autres outils.** Avec le runner `opencode`, la revue lance `opencode run --standalone --model <fournisseur>/<modèle>`, avec la clé et le fournisseur du compte pour ce seul processus. Pour une passerelle compatible OpenAI (`https://passerelle.example.com/v1/chat/completions`), déclare-la comme compte LiteLLM (`dotfiles account add --type litellm`, adresse `https://passerelle.example.com`) et utilise le runner `opencode` ; Claude Code, lui, attend le format de l'API Anthropic.

### Casquettes : un trousseau par rôle

> **Où vit ton contenu** ([ADR 0012](adr/0012-un-depot-de-contexte-par-casquette.md)) : aujourd'hui, toutes tes casquettes sont dans **un seul** dépôt de contexte, chez l'hébergeur que tu as choisi. Une session ne charge que sa casquette et `commun`, mais un agent peut **lire** les dossiers des autres casquettes dans le clone. La mémoire de `commun` part vers la passerelle IA de chaque casquette, celle de l'entreprise comprise. N'y mets que du contenu pro que ton employeur accepte de voir chez cet hébergeur. Un dépôt par casquette est prévu, plus tard.

Une **casquette** (pro, perso…) regroupe des comptes dotfiles de tout type. Elle est déclarée dans `casquettes.toml`, à la racine de ton dépôt de contexte, sans aucun secret ; un compte cité par aucune casquette relève de `commun`.

```bash
dotfiles casquette add pro
dotfiles casquette add perso
dotfiles set account gitlab-pro casquette pro      # "" = le rendre à commun
dotfiles set account github-perso casquette perso
dotfiles set casquette pro passerelle litellm      # compte IA de la casquette (ou : dotfiles ia use, dans son dossier)
dotfiles set casquette pro symbole ★              # son apparence (donnée à la création, voir la charte)
dotfiles casquette list                            # ● marque la casquette du dossier courant
secret init                                        # un trousseau par casquette, et secrets-commun
secret migrate                                     # y range les jetons de work-secrets, avec ton accord
```

- **La casquette active** est celle du compte git dont le dossier contient le dossier courant (`~/workspace/<compte>/…`, le plus précis l'emporte) ; ailleurs, seule `commun` s'applique.
- **Un trousseau par casquette**, avec son propre mot de passe : tant que `secrets-perso` est verrouillé, une session pro ne lit aucun jeton perso. `secret unlock` (sans argument) n'ouvre que celui du dossier courant et `commun`.
- **Chaque commande fait un commit** dans le dépôt de contexte et le pousse (hors ligne, `dotfiles brain sync` le poussera). Le fichier reste modifiable à la main : les commandes gardent tes commentaires. Le [cockpit](cockpit.md#casquettes-et-connecteurs) fait aussi ces modifications (casquettes et connecteurs) depuis le dépôt de contexte seul, sans toucher à ce Mac.
- **Les noms de comptes sont les mêmes partout** (l'export les transporte). `dotfiles doctor` signale une casquette qui cite un compte absent de ce Mac, un compte cité par deux casquettes, un trousseau manquant et les jetons encore dans `work-secrets`.
- **Quitter une casquette** (départ d'une entreprise) : `dotfiles casquette quitter <nom>`, élément par élément ([ADR 0011](adr/0011-quitter-une-casquette.md)). `casquette remove` refuse une casquette qui cite encore des comptes : ils passeraient à `commun`, et leurs jetons seraient lisibles depuis toutes les casquettes.
- **Retirer le module** : `secret migrate --back` remet d'abord les jetons dans `work-secrets`, le seul trousseau lu sans le module.

### Connecteurs partagés entre tes Mac (module brain)

Les serveurs MCP déclarés dans ton dépôt de contexte valent pour tous tes Mac : on les ajoute une fois, seul le jeton se saisit sur chaque machine. Ils vivent dans `acces/connecteurs.toml`, au format de `[[data.mcp]]` avec deux champs de plus, `casquette` et `portee` ([ADR 0004](adr/0004-casquettes-et-acces.md)) :

```toml
[[mcp]]
name = "gitlab"
command = ["npx", "-y", "gitlab-mcp"]
casquette = "pro"                                  # absent = commun, valable partout
portee = "local"                                   # local | distant | compte
vars = { GITLAB_URL = "https://gitlab.entreprise.example" }
secrets = { GITLAB_TOKEN = "mcp-pro-gitlab" }      # mcp-<casquette>-<connecteur>
```

- **Portées.** `local` (lancé sur le Mac, `command`) et `distant` (`url`) sont générés pour Claude Code et opencode. `compte` (branché au compte de l'appli Claude) est seulement déclaré : `dotfiles doctor` rappelle de le connecter.
- **Fusion.** La liste du dépôt de contexte s'ajoute à ta liste locale ; à nom égal, elle l'emporte.
- **Filtrage par casquette.** Un connecteur de casquette n'est jamais dans `~/.claude.json` ni dans `opencode.json` : une session pro ne voit pas ceux du perso.
  - *Claude Code* : un fichier par casquette (`~/.config/dotfiles/mcp/claude-<casquette>.json`), que `claude()` passe à `--mcp-config` selon le dossier courant. Tes autres serveurs restent chargés.
  - *opencode* : dotfiles écrit un `opencode.json` (config de projet) à la racine du dossier de chaque compte git de la casquette, `~/workspace/<compte>/`. Un fichier déjà présent et écrit à la main n'est jamais écrasé : dotfiles le signale. Vérifié dans la doc : la config de projet se fusionne avec la globale ; à confirmer à l'usage que opencode la trouve depuis un dépôt git situé plus bas dans le dossier.
- **Jetons.** Le secret s'appelle `mcp-<casquette>-<connecteur>` sur toutes les machines (`mcp-commun-…` sans casquette), sa valeur est propre à chacune ; il va dans le trousseau de la casquette. Un autre nom est refusé. `dotfiles doctor` liste les secrets manquants (`secret set mcp-pro-gitlab`). Le dépôt de contexte ne contient que le **nom** du secret.
- **Mise à jour.** `dotfiles brain sync` régénère les configs quand `connecteurs.toml` ou `casquettes.toml` a changé ; `dotfiles doctor` signale une génération en retard (`dotfiles regen`).

## Plusieurs Macs

Avec un dépôt distant, `dotfiles set brain machines on` fait écrire à chaque `brain sync` l'état de ce Mac dans `machines/<mac>.toml` : catalogue, langages, noms des serveurs MCP, outils IA, réglages macOS. Jamais de compte, d'adresse ni de jeton (le fichier passe par le contrôle de secrets). Les agents ne le chargent pas. `status` montre l'écart avec tes autres Macs, `dotfiles compare <mac> --aligner` ajoute ce qui manque. Voir [ADR 0014](adr/0014-plusieurs-macs.md).

## Ce qu'une session charge

`dotfiles brain contexte` (dans le dossier d'un projet) chiffre ce que dotfiles ajoute au début d'une session : consignes et mémoire chaude (et leur part du budget), fiche du projet, noms et descriptions des skills, avec une estimation en tokens (environ 3,5 caractères par token). Il nomme aussi les serveurs MCP de la casquette et de `commun`, et ceux de `~/.claude.json` : leurs définitions d'outils pèsent souvent plus que tout le reste, et seule la commande `/context` de Claude Code les mesure. La dernière revue y figure avec ce qu'elle a envoyé au modèle, les tokens consommés (entrée, sortie, cache) et son coût, et les revues du mois sur ce Mac sont totalisées par casquette (journal local `~/.local/state/dotfiles/revues.jsonl`, jamais versé au dépôt). Le coût est celui que donne l'outil (`claude -p --output-format json`, ou la somme des étapes d'`opencode run --format json`), estimé au tarif public du modèle : ta facture LiteLLM ou AWS fait foi, et un modèle que l'outil ne connaît pas (passerelle LiteLLM avec un nom maison) n'a pas de coût, seulement ses tokens.
