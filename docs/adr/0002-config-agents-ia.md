# ADR 0002 — Config des agents IA : garde-fous partagés, serveurs MCP et config Claude Code transportée

- Statut : accepté ; complétée par les ADR [0003](0003-modules-brain-cockpit.md) et [0004](0004-casquettes-et-acces.md)
- Date : 2026-12-09
- Issues : #36, #34

## Contexte

- Le profil Claude Code interdit à l'agent de lire les jetons (`secret`, `security`, `.env`, `~/.ssh`…). opencode n'avait aucune règle équivalente : tant que le trousseau est ouvert, un agent opencode pouvait lancer `secret get <compte>`.
- La config personnelle de Claude Code (serveurs MCP, `CLAUDE.md` global, skills, commandes, agents, hooks) n'était ni décrite ni sauvegardée : à la réinstallation du Mac, il fallait la reconstituer.
- Règle du dépôt : rien de personnel ni de secret n'y est versionné. Les serveurs MCP qui demandent un jeton le lisent dans une variable d'environnement, que Claude Code écrit en clair dans `~/.claude.json`.

## Décision

### 1. Les mêmes garde-fous pour opencode, en fin de liste

`home/dot_config/dotfiles/garde-fous/opencode.json` décrit les règles `permissions` d'opencode v2 (`action`, `resource`, `effect`). Le générateur les ajoute à tous les profils opencode. opencode applique la **dernière** règle qui correspond : les règles de dotfiles sont replacées en fin de liste à chaque génération, et celles ajoutées à la main sont gardées devant. Une règle que dotfiles ne pose plus est retirée (suivi par `opencode.json.dotfiles-applied`).

Les deux outils interdisent aussi `docker-credential-dotfiles` et `dotfiles-secret-exec`, qui peuvent renvoyer ou transmettre un jeton.

**Complément (décembre 2026, #185 et #186).**
- **Policies.** Une règle `permissions` de la config globale peut être levée par l'`opencode.json` d'un projet : la config la plus proche l'emporte, et la dernière règle qui correspond gagne. Le générateur pose donc aussi chaque interdiction en policy (`experimental.policies`, action `tool.use`, ressource `<action>:<motif>`). Une policy ne fait que refuser, et une policy globale l'emporte sur celle d'un projet. Les policies ne disent rien de `~` : `~/x` y devient `*x`, qui couvre le chemin absolu comme le chemin relatif. Le nom `experimental.policies` est lu par toutes les versions récentes d'opencode (les plus récentes le fusionnent dans `policies`). Les policies posées à la main sont gardées devant celles de dotfiles, comme les permissions.
- **Écritures.** Les deux outils refusent aussi l'**édition** du code de dotfiles, de ses réglages et clés de confiance, de la config des agents, des fichiers du shell, de git, de mise, de `~/.ssh` et de `~/Library/LaunchAgents` (Claude Code : `Edit(…)`, qui couvre tous ses outils d'écriture ; opencode : action `edit`). Ces fichiers s'exécutent ou protègent des jetons hors de la session de l'agent. Une écriture par le shell n'est pas arrêtée : ce sera le rôle d'une sandbox (#211). En complément, `doctor`, `status` et la barre des menus signalent un fichier de `~/.local/bin` ou `~/.local/lib/dotfiles` qui diffère du dépôt (`chezmoi verify`).

### 2. Les serveurs MCP : une liste locale, deux outils, jetons au trousseau

`[data]` gagne une liste `mcp`, non versionnée comme `accounts` et `apps`. Le générateur lit la config avec un vrai lecteur TOML : listes et tables sont permises.

```toml
[[data.mcp]]
name = "flux"
command = ["npx", "-y", "flux-mcp"]
vars = { MCP_MODE = "stdio", FLUX_API_URL = "https://flux.example.com" }
secrets = { FLUX_API_KEY = "mcp-flux" }     # variable → secret du trousseau
tools = ["claude"]                         # facultatif : les deux outils par défaut

[[data.mcp]]
name = "grille"
url = "https://grille.example.com/mcp/abc"
header = "x-mcp-token"                    # facultatif : jeton dans un en-tête
header_prefix = ""                         # ex. "Bearer "
secret = "mcp-grille"
```

Cette liste génère `mcpServers` de `~/.claude.json` et `mcp.servers` d'`opencode.json` (format v2 : `type local`, `command` en tableau, `environment`). Le générateur note ce qu'il a posé (`claude-mcp.json`, `opencode-mcp.json`) : un serveur retiré de la config disparaît, sauf s'il a été modifié à la main ; ceux ajoutés autrement ne sont jamais touchés.

**Jetons.** Un serveur à jeton est lancé par `dotfiles-secret-exec VAR=secret[:préfixe]… -- commande…`, qui lit chaque jeton dans le trousseau, le place dans sa variable, puis remplace son processus par la commande. Un serveur distant à en-tête passe par `mcp-remote`, avec l'argument `--header Nom:{{DOTFILES_MCP_HEADER}}` : le lanceur transforme `{{VAR}}` en `${VAR}`, que `mcp-remote` remplace par la valeur. Les configs des outils ne contiennent ni le jeton ni `${…}` (Claude Code développerait lui-même cette forme au chargement).

**Reprise.** `dotfiles mcp adopt` lit les serveurs existants des deux outils, classe les variables (nom en `*KEY*`, `*TOKEN*`, `*SECRET*`… ou valeur au motif d'un jeton connu), range les jetons dans le trousseau, déclare le serveur, puis propose de supprimer les sauvegardes qui contiennent encore ces jetons.

### 3. La config Claude Code voyage dans l'export

`dotfiles export` ajoute une section `[claude]` : une archive tar.gz encodée en base64 de `CLAUDE.md`, `settings.json`, `keybindings.json`, `skills/`, `commands/`, `agents/`, `hooks/` et `output-styles/` (de `~/.claude`). L'historique des sessions et le reste de `~/.claude` en sont exclus. Un export reste un seul fichier.

- À l'export, les fichiers sont fouillés à la recherche d'un jeton avant d'être encodés (l'encodage cacherait un jeton au contrôle de l'import).
- À l'import, l'archive est vérifiée (chemins relatifs, éléments attendus seulement, aucun jeton), puis restaurée **avant** l'apply : le profil dotfiles se refusionne ensuite dans `settings.json`. Un fichier présent et différent n'est remplacé qu'avec l'accord de l'utilisateur ; l'ancien est gardé dans `~/.claude/.avant-import/`.
- Les exports plus anciens, sans section `[claude]`, restent valables.

## Conséquences

- Le dépôt ne contient toujours rien de personnel ; un export suffit pour retrouver Claude Code à l'identique sur un nouveau Mac.
- Un serveur distant à en-tête dépend de `mcp-remote` (téléchargé par `npx`, donc de Node). Sa version est épinglée (`DOTFILES_MCP_REMOTE`, #47) : il reçoit le jeton, une version piégée le ferait fuiter.
- `adopt` reconnaît les jetons par le nom de la variable ou un motif connu : un jeton au nom inhabituel reste une variable ordinaire, visible dans le plan affiché avant l'accord.
- Les garde-fous sont contournables (grep sur un fichier, commande détournée) : ils réduisent le risque sans le supprimer.
- Un serveur MCP avec jeton ne démarre pas si le trousseau est verrouillé.

## Alternatives écartées

- **Versionner la config Claude Code dans ce dépôt** (`home/dot_claude/`) : plus simple, mais contraire à la règle « rien de personnel » et inutile, puisque l'export existe déjà.
- **Un second dépôt privé pour la config Claude** : une mécanique de plus à maintenir pour le même résultat que l'export.
- **Écrire le jeton MCP dans `~/.claude.json`** : c'est ce que fait `claude mcp add --env` ; refusé, un jeton ne doit jamais être écrit sur disque.
- **`headersHelper` de Claude Code** pour les en-têtes : propre, mais des en-têtes non transmis ont été signalés, et opencode n'a pas d'équivalent ; `mcp-remote` marche à l'identique pour les deux.
- **`{env:VAR}` d'opencode** : il faudrait le jeton dans l'environnement du service opencode, qui le garderait tant qu'il tourne.
- **Les `policies` d'opencode** (refus impossible à lever) : plus fortes, mais leur format n'est pas encore stable dans la documentation d'opencode v2. À reconsidérer.
