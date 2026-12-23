# Dépannage

[← README](../README.md)

Premier réflexe : `dotfiles doctor`, qui vérifie l'installation et teste chaque jeton.

| Symptôme | Cause et solution |
|---|---|
| `brew install datichb/tap/dotfiles` : « No available formula » | Le tap n'est pas encore à jour : `brew update`, puis relance. La formule arrive avec la première version publiée qui la contient |
| `install.sh` (Homebrew) : « La config pointe vers …, pas vers ce dossier » | Une installation précédente par clone : ta config chezmoi pointe vers ce clone. Garde-le (et mets à jour par git), ou remplace `sourceDir` dans `~/.config/chezmoi/chezmoi.toml` par `/opt/homebrew/opt/dotfiles/libexec`, puis relance |
| `brew upgrade` : « Not upgrading 1 pinned package: dotfiles » | Normal : la formule dotfiles est épinglée pour que seul `dotfiles update` la mette à jour (aperçu, retour possible). Lance `dotfiles update` |
| `dotfiles update` (Homebrew) : « dotfiles n'est plus installé par Homebrew » | La formule a été désinstallée : `brew install datichb/tap/dotfiles`, puis `dotfiles update` |
| `dotfiles: command not found` | Terminal ouvert avant l'installation : `exec zsh` |
| git demande un identifiant, ou `HTTP Basic: Access denied` | Jeton absent, incorrect ou révoqué. `dotfiles doctor` le dit ; puis `secret set <compte>` |
| `chezmoi apply a échoué` (après `app add`, `update`…) | Un fichier géré par chezmoi a été modifié hors de lui ; la liste est affichée. `chezmoi diff <fichier>` montre la différence, `chezmoi apply --force <fichier>` reprend la version du dépôt |
| `403` au clone | Jeton reconnu mais droits insuffisants : scopes du jeton, ou rôle sur le projet (Reporter minimum pour cloner) |
| `Author identity unknown` | Tu es hors d'un dossier de compte : c'est voulu |
| Le mauvais compte est utilisé | `dotfiles which` dans le dossier ; le dossier doit s'appeler exactement comme le compte |
| `… is not trusted, run mise trust` | Mode paranoïaque de mise : regarde le fichier, puis `mise trust` |
| chezmoi : `… has changed since chezmoi last wrote it` | Un outil a modifié le fichier. `d` pour voir, `o` pour écraser ; mets tes réglages perso dans `~/.gitconfig.local` ou `~/.zshrc.local` |
| opencode : « Authentication Error, No api key passed in » | La clé n'a pas été passée : lance opencode par la commande `opencode` de dotfiles (qui lui donne la clé du compte du dossier), pas par le binaire directement ([Plusieurs comptes](outils-ia.md#plusieurs-comptes--lequel-sert-où)) |
| Serveur MCP « failed » (`/mcp` dans Claude Code, `opencode mcp list`) | Trousseau verrouillé ou jeton absent : `secret unlock` (`dotfiles mcp list` montre les jetons manquants), puis relance le serveur. Serveur lancé par `npx` : Node doit être installé (`dotfiles runtime add node`) |
| Une mise à jour de dotfiles casse quelque chose, ou `chezmoi apply` a échoué pendant `dotfiles update` | `dotfiles update --revenir` réapplique la version d'avant ; le prochain `dotfiles update` repropose la nouvelle |
| `dotfiles update` : « Modifications locales », « divergé » ou autre branche | Le dépôt n'est pas dans l'état attendu : regarde `git -C ~/workspace/<compte>/dotfiles status`, mets tes changements de côté (`git stash`) ou repasse sur `main`, puis relance |
| `git commit` échoue : « phrase de passe de la clé de signature illisible » | Trousseau verrouillé : `secret unlock`, puis recommence. `dotfiles doctor` teste la signature |
| Commits « Unverified » sur GitHub / GitLab | La clé de signature de ce Mac n'est pas déclarée, ou l'email du commit n'est pas vérifié sur ton compte : `dotfiles sign list`, puis déclare la clé (voir [Toutes les commandes](commandes.md#commits-signés)) |
| Revue brain : « format de conversation non reconnu » | Claude Code ou opencode a changé le format de ses conversations : la revue s'arrête plutôt que de conclure « rien à retenir ». Ouvre une issue sur dotfiles avec la structure d'une ligne du fichier (ses clés, sans le texte). `dotfiles status`, `brain status` et la barre des menus l'affichent jusqu'à la revue suivante |
| starship : `timed out` | Pour git : premier lancement, souvent lent, sans conséquence. Pour un langage (`node`, `python`… à travers `mise/shims`) : l'invite ne lit plus les versions des langages : fais `dotfiles update`. Si l'avertissement reste, `time ~/.local/share/mise/shims/node --version` dans le projet : au-delà d'une seconde, `mise doctor` (version absente qu'il essaie d'installer, config non approuvée : `mise trust`) |
| L'invite affiche des cases vides | `DOTFILES_NERD_FONT=1` sans police Nerd choisie dans le terminal : choisis-la, ou retire la ligne de `~/.zshrc.local` ([L'invite](personnaliser.md#linvite-starship)) |
| `dotfiles-api-key : clé « … » refusée, elle partirait vers …` | Un réglage de projet (`.claude/settings.json`) change l'adresse de la passerelle, hors de la fonction `claude` (extension d'éditeur, appli de bureau) : la clé n'est pas donnée, c'est voulu. Regarde le bloc `env` de ce fichier ; dans le terminal, `claude` n'est pas concerné (recherche) |
| `opencode ne démarre pas : aucun compte IA autorisé ici` | Aucun compte IA pour la casquette de ce dossier : `dotfiles ia` montre lesquels servent où ; `dotfiles set casquette <nom> passerelle <compte>`, ou `DOTFILES_GATEWAY=<compte> opencode` pour une fois ([Plusieurs comptes](outils-ia.md#plusieurs-comptes--lequel-sert-où)) |
| `Le serveur local http://127.0.0.1:… ne répond pas` | Modèle local arrêté : lance LM Studio (`lms server start`) ou `ollama serve` |
| Dans une session d'agent, git demande un identifiant ou `gh` dit « non authentifié » | Le compte a un jeton des agents, mais il est illisible (trousseau verrouillé, jeton supprimé) : l'agent ne reçoit jamais le tien à la place. `secret unlock`, ou `dotfiles account agent <compte>` pour le reposer ; `dotfiles ici` le montre |
| `doctor` : « … : encore un compte agent séparé (ancien format…) » | Ancien modèle (un second compte avec son dossier) : `dotfiles account agent <compte>` le convertit en jeton des agents du compte, sans ressaisie ([ADR 0016](adr/0016-jeton-agent-rattache.md)) |
| `doctor` : « serveur en erreur (500) … le jeton n'est pas en cause » | Le serveur, ou un intermédiaire, est en erreur : souvent un réseau privé ou un VPN coupé, parfois une panne. Le jeton n'a pas pu être vérifié, mais il n'est pas en cause (un jeton refusé donne 401, des droits insuffisants 403). Relance une fois sur le bon réseau |
| `doctor` : « redirigé (302) …, souvent vers une page de connexion » | L'adresse répond par une redirection, en général vers la connexion d'un réseau privé : connecte-toi (VPN), puis relance `dotfiles doctor` |
| `husky - pre-commit script failed (code 127)` | Les hooks du projet lancent un outil (`npx lint-staged`…) absent de ce Mac, souvent parce que les dépendances ne vivent que dans un conteneur : fais passer les hooks par le conteneur (fichier `.husky/…` du projet, décision d'équipe), ou `dotfiles hooks activer <dossier> --retirer` |
| Terminal lent à s'ouvrir | `dotfiles bench`, puis voir ci-dessous |

## Hooks git : gitleaks ne tourne pas dans un dépôt

dotfiles pose ses hooks par un `core.hooksPath` global (`~/.config/git/hooks`) : gitleaks avant chaque commit, puis les hooks du dépôt (`.git/hooks`). Un `core.hooksPath` **local** prend le dessus, et gitleaks ne tourne plus dans ce dépôt, sans rien dire. `dotfiles doctor` liste ces dépôts (`git config --local core.hooksPath` pour vérifier).

- **husky 9** : dotfiles pose le relais `~/.config/husky/init.sh`, que husky charge avant chaque hook d'un projet : les hooks de dotfiles (gitleaks) passent avant ceux du projet, et `doctor` ne signale plus le dépôt ([ADR 0017](adr/0017-hooks-des-projets.md)). Un projet dont les hooks n'ont jamais été activés sur ce Mac (`npm install` fait dans un conteneur, par exemple) : `dotfiles hooks activer <dossier>`, sans `npm install` ni rien de versionné. Limite : husky ne lance rien (ni le relais) pour un hook que le projet n'a pas ; sans `.husky/pre-commit`, gitleaks ne tourne pas au commit, et `doctor` le signale. husky 8 n'est pas couvert : le dépôt reste signalé.
- **pre-commit** (le framework Python) : il refuse de s'installer quand un `core.hooksPath` global existe. Dans ce dépôt seulement : `git config --local core.hooksPath .git/hooks`, puis `pre-commit install`, et ajoute gitleaks à sa config (`repo: https://github.com/gitleaks/gitleaks`, hook `gitleaks`). Le dépôt est alors signalé par `doctor`, ce qui est attendu.

## Lenteur du shell

`dotfiles bench` mesure le socle de macOS (zsh + `/etc/zshrc`, qu'on ne touche pas), le démarrage, puis le **premier prompt** : invite starship calculée et plugins de saisie chargés, c'est-à-dire ce que tu ressens. Objectif : notre config ajoute 150 ms au plus jusqu'au premier prompt (même objectif dans `~/.zshrc`).

Pour trouver ce qui coûte :
- **Démarrage et plugins de saisie** : `bench` découpe ce que notre config ajoute (démarrage, invite, plugins) ; `dotfiles bench --detail` liste les fonctions les plus coûteuses (zprof chargé avant `~/.zshenv`, plugins compris), puis le coût de chaque plugin de saisie chargé seul. Les plugins se chargent juste après l'affichage du prompt : ce que tu tapes pendant ce temps attend, mais n'est pas perdu.
- **Invite** : la ligne « dont invite starship » donne son coût dans le dossier courant ; `starship timings` le détaille par module. Un langage qui coûte des centaines de ms lance sans doute son programme à travers un shim de mise : son `format` ne doit utiliser ni `$version`, ni `$style` pour nodejs (sa couleur dépend de la version). Un test le vérifie.

Déjà réglé : sessions du Terminal désactivées (`~/.zshenv`), mise sans calcul au démarrage (shims), init précompilés, autosuggestions et coloration chargées juste après le prompt, depuis une copie précompilée dans `~/.cache/zsh/plugins` (une par version de Homebrew ; les anciennes peuvent être supprimées à la main) et sans les processus que fast-syntax-highlighting lance d'habitude (sa coloration propre à git, qui lançait git à chaque touche et mettait en rouge des options valides, est désactivée) (`uname`, `mkdir`).
