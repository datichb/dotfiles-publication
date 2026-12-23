# Sécurité

[← README](../README.md)

> **Un jeton a peut-être fuité ?** `dotfiles incident`, voir [En cas de fuite](incident.md).

**Dans cette page**

- [Les jetons](#les-jetons) : où ils vivent, comment ils arrivent aux outils
- [Outils IA](#outils-ia) : la clé de la passerelle, selon l'outil
- [Agents IA](#agents-ia) : leur propre jeton, ce qu'ils peuvent et ne peuvent pas faire
- [Le trousseau](#le-trousseau) : verrouillage, casquettes, journal d'accès
- [Git et le terminal](#git-et-le-terminal) : gitleaks, hooks, historique, signature
- [Ce qui sort du Mac](#ce-qui-sort-du-mac) : dépôt de contexte, export, serveurs MCP
- [Skills : du code que l'agent exécute](#skills--du-code-que-lagent-exécute)
- [Vérifier ce qui arrive par `dotfiles update`](#vérifier-ce-qui-arrive-par-dotfiles-update) : installé par Homebrew
- [Signature des commits à la mise à jour](#signature-des-commits-à-la-mise-à-jour) : installé en clonant le dépôt

## Les jetons

- **Les jetons** sont lus au moment où une commande en a besoin, et passés à cette seule commande. Ils ne sont jamais écrits dans un fichier, ni exportés dans le shell, ni passés en argument (visible dans la liste des processus).
- **Hors de tout dossier de compte**, git et `gh` reçoivent quand même le jeton s'il n'y a qu'un seul compte de ce type (repli « compte unique ») : un dépôt douteux cloné dans `/tmp`, par exemple, en profite. Avec plusieurs comptes du même type, la commande passe sans jeton.
- **Expiration et droits** : pour GitHub et GitLab, `secret set` et `doctor` lisent la date d'expiration chez l'hébergeur (l'alerte à 14 jours repose dessus) et signalent les droits plus larges que ce dont git a besoin (`delete_repo`, `admin:*`, `api`…).
- **Docker (ghcr.io)** : le jeton passe par l'assistant d'identifiants `docker-credential-dotfiles`, jamais par `docker login` ni `~/.docker/config.json`.
- **Services** (`--type service`) : la variable n'est posée que pendant la commande enveloppée, et seulement dans le dossier prévu ; `PATH`, `HOME` et les variables sensibles ne peuvent pas être utilisées.
- **Ce qui ressemble à un jeton** est reconnu par un seul motif (`home/dot_local/lib/dotfiles/secret-pattern`), partagé par le filtre d'historique, l'export/import, la détection des serveurs MCP et le dépôt de contexte : GitLab (`glpat-`, `glptt-`, `gldt-`, `glrt-`…), GitHub, OpenAI et Anthropic (`sk-`), Bedrock, Slack (`xox…`), AWS (`AKIA…`, `ASIA…`) et npm (`npm_…`). Pour un nouveau format, ajoute-le dans ce fichier et un exemple dans `tests/run.sh`. Aucun motif n'est exhaustif : ne compte pas dessus pour un jeton d'un autre format.

## Outils IA

- **Claude Code + LiteLLM** : la clé n'est dans aucun environnement. Claude Code la demande lui-même à `dotfiles-api-key` (son `apiKeyHelper`), que l'agent n'a pas le droit de lancer. Elle n'est donnée que si Claude Code l'enverra à l'adresse du compte : un `.claude/settings.json` de projet approuvé qui changerait `ANTHROPIC_BASE_URL` (extension d'éditeur, appli de bureau : hors de `claude()`) obtient un refus, noté au journal (recherche).
- **Claude Code + Bedrock** : la clé est dans l'environnement de `claude`, mais `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1` la retire de celui des commandes de l'agent, de ses hooks et des serveurs MCP.
- **opencode** : la clé est dans l'environnement d'`opencode` (un serveur privé par session, `--standalone`), donc des commandes de l'agent. opencode n'offre pas d'équivalent : dotfiles interdit seulement les façons directes de l'afficher (`env`, `printenv`, le nom de la variable). C'est contournable.
- **Plusieurs comptes** : un compte de casquette ne sert que dans les dossiers de sa casquette (ou un compte `commun` partout). Le filtre vaut pour `claude`, `opencode` et `dotfiles-api-key`, y compris avec `DOTFILES_GATEWAY` : voir [Outils IA](outils-ia.md#plusieurs-comptes--lequel-sert-où).
- **Modèle local** (LM Studio, Ollama sur ton Mac) : pas de clé à garder ; si tu en déclares une, elle suit la même règle que celle de la passerelle.

## Agents IA

- **Un jeton pour toi, un jeton pour l'agent** ([ADR 0016](adr/0016-jeton-agent-rattache.md)) : `dotfiles account agent <compte>` donne au compte git un second jeton, à droits réduits, rangé sous `<compte>--agent` dans le même trousseau. Ce n'est pas un second compte : même dossier, même login, même hôte. Quand la commande vient d'un agent, `git`, `gh` et `glab` utilisent ce jeton au lieu du tien. L'appelant est reconnu par `CLAUDECODE=1` (posé par Claude Code), par `DOTFILES_AGENT` (posé par la fonction `opencode()` de dotfiles, pour l'interface et `run`), et par les marqueurs que posent Gemini CLI, Cursor, Codex et Copilot CLI sur les commandes de leur agent (recherche). Copilot dans VS Code et les assistants JetBrains n'en posent pas : ils reçoivent ton jeton. Si le jeton des agents est déclaré mais illisible, l'agent n'a aucun jeton : jamais de repli sur le tien. Sans lui, rien ne change ; `dotfiles doctor` (section « Agents IA ») liste les comptes git dont les agents utilisent ainsi le jeton complet. C'est le vrai levier : les garde-fous ci-dessous portent sur le texte des commandes et restent contournables, un jeton réduit limite ce qu'un jeton qui fuit permet de faire.
- **gh / glab** : ce sont deux programmes de dotfiles (`~/.local/bin/gh` et `glab`), pas des fonctions zsh : ils marchent aussi dans les shells non interactifs que lancent les agents (opencode, Cursor…), qui ne lisent pas `~/.zshrc`. Ils passent le jeton du compte du dossier à la seule commande lancée, puis exécutent le vrai programme (le premier du `PATH` qui n'est pas eux). L'agent utilise donc ton jeton à travers `gh` et `glab` (c'est voulu), ou le jeton des agents du compte s'il en a un (voir ci-dessous). Il ne peut pas le faire afficher : `gh auth token`, `gh auth git-credential` et `auth status --show-token` sont refusés quand la commande vient d'un agent reconnu. Pour un agent, `gh` et `glab` tournent aussi sans tes alias ni tes extensions (dossiers de config vides, jetés après la commande ; `alias`, `extension` et `ext` sont refusés), car un alias shell ou une extension hérite du jeton et pourrait l'afficher ; et `--hostname` ne peut viser que l'hôte du compte, pour qu'un jeton GitHub Enterprise ne parte pas ailleurs. `~/.local/bin` doit précéder les autres dossiers dans le `PATH` (c'est le cas dans `~/.zshrc`) ; `dotfiles doctor` le vérifie.
- **Limite** : un marqueur d'environnement est un confort, pas une barrière. Un agent peut le retirer (`env -u CLAUDECODE …`) et retomber sur ton jeton. Pour que ce contournement ne passe pas en silence, enregistre ton jeton avec `secret set <compte> --confirm` : macOS demande alors une confirmation à chaque lecture.
- **À prévoir côté GitLab** : un jeton de projet (rôle Reporter ou Developer, `api` ou `read_api`, sans `write_repository` si l'agent ne pousse pas), une expiration courte, `main` protégée. Copilot dans VS Code et les assistants JetBrains ne se signalent pas (voir plus haut) ; une session d'agent isolée dans un conteneur n'existe pas encore.
- **Commits** : l'identité des commits reste celle du dossier (donc la tienne). Seul le jeton change.
- **Garde-fous** : Claude Code et opencode reçoivent les mêmes interdictions (lancer `security`, `secret` ou les assistants d'identifiants, lire `.env`, `~/.ssh` ou les clés, modifier le code de dotfiles ou la config du shell) : détail dans [Outils IA](outils-ia.md#garde-fous). Ce sont des garde-fous, pas une garantie : le jeton réduit est le vrai levier. Les autres outils (Cursor, Copilot, Gemini CLI…) ont les leurs, que dotfiles ne règle pas.

## Le trousseau

- **Le trousseau** se verrouille après 15 minutes d'inactivité (réglable : `secret timeout <minutes>`) et à la mise en veille. Tant qu'il est ouvert, un programme lancé sous ta session peut le lire sans invite : c'est une limite de macOS. Pour les jetons d'administration ou d'écriture, `secret set <nom> --confirm` retire toute application de confiance : macOS demande alors une confirmation à chaque lecture, même trousseau ouvert. À réserver aux jetons que tu n'utilises pas en continu : les assistants d'identifiants (git, docker, npm) demanderaient aussi confirmation à chaque appel. Claude Code et opencode interdisent donc à l'agent de lancer `security`, `secret` ou les assistants d'identifiants de dotfiles, et de lire `.env`, `~/.ssh` ou les clés. C'est un garde-fou, pas une garantie : une recherche de texte (grep) ou une commande détournée passe encore. Les voies les plus simples sont fermées : chemins complets des assistants (`*/bin/…`), `git -c … credential fill`, traces de git qui affichent l'en-tête d'authentification (`GIT_TRACE*`, `GIT_CURL_VERBOSE`). Les agents n'ont pas non plus le droit de modifier le code de dotfiles, la config des agents, les clés de confiance ni les fichiers du shell et de git (voir [Outils IA](outils-ia.md#garde-fous)) : un `common.sh` modifié lirait tous les jetons au prochain `git fetch`, hors de l'agent. Seuls ses outils d'édition sont arrêtés, pas une écriture par le shell ; `dotfiles doctor` signale un fichier de dotfiles qui diffère du dépôt. Pour opencode, les interdictions sont aussi des policies globales, qu'un `opencode.json` de projet ne peut pas lever. Ne lance pas un agent sur un projet en qui tu n'as pas confiance avec le trousseau ouvert (`secret lock`).
- **Un trousseau par casquette** (module brain, [ADR 0004](adr/0004-casquettes-et-acces.md)) : `secrets-pro`, `secrets-perso`, `secrets-commun`, chacun avec son mot de passe. Un trousseau verrouillé n'est lisible par aucune session : garde fermé celui de la casquette que tu n'utilises pas.
- **Journal d'accès** : chaque lecture d'un jeton par un assistant de dotfiles (git, docker, `gh`/`glab`, serveurs MCP, clé IA) ajoute une ligne à `~/.local/state/dotfiles/acces.log` : date, jeton, appelant (toi, `claude`, `opencode`…), usage, dossier, jamais la valeur. `secret journal` les résume ; `dotfiles status` et la barre des menus montrent les lectures du jour par des agents. Il montre ce que les agents font avec tes jetons ; il ne voit pas une lecture qui contournerait les assistants (le trousseau lu directement par `security`).

## Git et le terminal

- **gitleaks** bloque tout commit contenant un secret, dans tous les dépôts. Les hooks propres à chaque dépôt continuent de s'exécuter. Un dépôt qui pose son propre `core.hooksPath` (husky le fait à chaque `npm install`) masque les hooks de dotfiles, gitleaks compris ; pour husky 9, dotfiles pose un relais (`~/.config/husky/init.sh`) qui les relance avant ceux du projet ([ADR 0017](adr/0017-hooks-des-projets.md)). Pour les autres cas (husky 8, autres outils, projet husky sans `.husky/pre-commit`) : `dotfiles doctor`, `dotfiles status` et la barre des menus listent ces dépôts ; la parade est dans [Dépannage](depannage.md#hooks-git--gitleaks-ne-tourne-pas-dans-un-dépôt).
- **Clés de signature** : une par compte et par Mac (`~/.ssh/dotfiles-sign-<compte>`), chiffrée par une phrase de passe aléatoire rangée dans le trousseau. Les agents IA ont l'interdiction de lire `~/.ssh` et de lancer l'outil qui fournit la phrase de passe (garde-fou, voir plus haut). La clé privée n'est jamais exportée.
- **L'historique** n'enregistre jamais une commande qui semble contenir un jeton, ni une commande précédée d'une espace.
- **mise** est en mode paranoïaque : la config d'un projet doit être approuvée (`mise trust`), puis ré-approuvée si elle change. Une fois approuvée, elle peut exécuter du code avec tes droits : lis-la avant.
- **Ce dépôt exécute du code sur le Mac de chaque utilisateur** (scripts chezmoi). L'accès en écriture est donc réservé aux mainteneurs, et tout changement passe par une pull request relue. Cette relecture est une règle d'équipe : GitHub ne l'impose pas sur ce dépôt privé, mais `dotfiles update` refuse d'avancer si un seul des nouveaux commits n'est pas signé par une clé de confiance (voir ci-dessous).
- `dotfiles doctor` signale les outils à mettre à jour : les correctifs de sécurité arrivent par là.
- `dotfiles doctor` signale les outils à mettre à jour : les correctifs de sécurité arrivent par là.

## Ce qui sort du Mac

- **Le dépôt de contexte est unique** (module brain, [ADR 0012](adr/0012-un-depot-de-contexte-par-casquette.md)) : il contient toutes tes casquettes, chez l'hébergeur que tu as choisi. Ce qu'une session charge est filtré par casquette, ce qu'un agent peut lire dans le clone ne l'est pas. La mémoire de `commun` part vers la passerelle de chaque casquette, qui peut journaliser. Un dépôt par casquette est prévu, plus tard.
- **Usage des skills et revues** : le dépôt de contexte reçoit le nom des skills utilisées, leur casquette, le projet (retirable par casquette : `dotfiles set casquette <nom> usage sans-projet`) et le jour, jamais l'heure ni le contenu d'une session. Le coût des revues reste sur ce Mac (`~/.local/state/dotfiles/revues.jsonl`).
- **Serveurs MCP** : leurs jetons restent dans le trousseau. Les configs de Claude Code et d'opencode ne contiennent que la commande `dotfiles-secret-exec`, qui lit le jeton au démarrage du serveur. `dotfiles mcp adopt` sort du clair les jetons déjà écrits, et propose de supprimer les sauvegardes qui les contiennent ; il reste à les renouveler.
- **L'export** contient ta config Claude Code (`~/.claude/CLAUDE.md`, skills…), jamais l'historique des sessions. `--chiffre` le chiffre avec une phrase de passe (age), pour le ranger dans un cloud. Il est refusé si un de ces fichiers contient quelque chose qui ressemble à un jeton. **N'importe que tes propres exports** : ils contiennent des commandes exécutées sur le Mac (hooks de Claude Code, serveurs MCP). À l'import, l'archive de la config Claude Code est refusée dès qu'elle contient autre chose que des fichiers et des dossiers (lien symbolique, lien physique, tube…), mais rien ne contrôle ce que font les hooks et les serveurs MCP d'un export étranger.

## Skills : du code que l'agent exécute

Une skill n'est pas qu'un texte : elle peut contenir des scripts, que l'agent lance avec tes droits. Les skills viennent donc de ce que tu as écrit ou relu.

- **`dotfiles brain skills adopt`** copie dans le dépôt de contexte une skill déjà présente sur le Mac (`~/.claude/skills`, `.agents/skills`, `.opencode/skills`, y compris celles d'un `npx skills add`). **Jamais automatique** : tu choisis chaque skill et sa portée. Rien n'est déplacé ni remplacé par un lien : l'original reste en place.
- **Contrôles avant la copie** : secrets, consignes cachées et caractères invisibles dans tous les fichiers (la valeur trouvée n'est jamais affichée) ; refus d'un fichier binaire, d'un lien symbolique ou d'une skill trop volumineuse. Un refus n'écrit rien.
- **Relecture obligatoire quand il y a du code** : tout fichier qui n'est pas de la documentation (script, exécutable, dossier `scripts/`) doit être relu. En interactif, tu tapes le nom de la skill pour le confirmer ; sinon, `--relu` après l'avoir fait.
- Une skill qui **vient avec un projet** et que tu adoptes vers la portée du projet est marquée `metadata.origine: projet` : dotfiles la suit et la signale si elle ne sert plus, mais ne la range, ne la déplace ni ne la modifie jamais tout seul. Le curateur ne touche qu'aux skills que dotfiles gère (commun, casquettes, `skills add --projet`). L'usage noté (nom de la skill, casquette, nom du projet) ne contient aucun contenu de session.
- Les skills récupérées par `npx` restent **non gérées** tant qu'elles ne sont pas adoptées. Une skill non gérée portant le même nom qu'une skill gérée la masque : `dotfiles brain skills apply` le signale.

## Vérifier ce qui arrive par `dotfiles update`

Deux façons d'installer, deux vérifications ([ADR 0020](adr/0020-livraison-homebrew.md)) :

- **Installé par Homebrew** : chaque version est une archive publiée, dont l'empreinte (`sha256`) est écrite dans la formule du tap `datichb/tap`. Homebrew refuse une archive qui ne correspond pas. La confiance repose donc sur le tap, mis à jour seulement par la release du dépôt public, après une CI verte. La formule est **épinglée** (`brew pin dotfiles`) : aucun `brew upgrade` ne l'installe sans passer par `dotfiles update`, qui demande avant d'installer, montre l'aperçu, et garde la version d'avant (`dotfiles update --revenir`). `dotfiles trust` et `--no-verify` ne servent pas dans ce mode.
- **Installé en clonant le dépôt** : chaque commit est vérifié par sa signature, ci-dessous.

## Signature des commits à la mise à jour

`dotfiles update` vérifie chaque commit à récupérer **avant** de toucher au dépôt ou d'appliquer quoi que ce soit. Sont acceptés :

- un commit signé par une de **tes clés SSH** de signature (les comptes git de ce Mac) ;
- une fusion de pull request faite sur GitHub, signée par **la clé de GitHub**, dont l'empreinte est épinglée dans le code (`common.sh`). Cela suppose `gpg` (installé avec le socle : `brew install gnupg`). La signature ne suffit pas : GitHub signe aussi avec cette clé une modification faite dans l'interface web directement sur `main`, ou un commit créé par l'API. dotfiles demande donc à l'API de GitHub (`commits/<sha>/pulls`, avec le jeton du dossier pour un dépôt privé) qu'une pull request **fusionnée dans `main`** porte le commit. Sans réponse de l'API, le commit est refusé : on ne sait pas, donc non ([ADR 0015](adr/0015-preuve-de-pull-request.md)).

Ces clés sont figées sur ce Mac, dans `~/.config/dotfiles/trust/`, au premier `update` (ou par `dotfiles trust init`, lancé aussi par `install.sh`). Un commit du dépôt ne peut pas les modifier. Après l'ajout d'un compte git, `dotfiles trust init --force` reprend tes clés. `dotfiles trust` montre ce qui est figé.

Si un commit est refusé, rien n'est modifié et le message nomme les commits en cause. Après relecture (`git -C <dépôt> log -p HEAD..origin/main`), `dotfiles update --no-verify` passe outre.

Limites : une fusion prouvée prouve qu'elle est passée par une pull request avec les droits d'écriture, pas qu'elle a été relue (la protection de branche n'est pas disponible sur ce dépôt privé). Le contrôle bloque un commit poussé sans signature ou avec une autre clé, pas un compte GitHub compromis qui fusionnerait sa propre pull request.
