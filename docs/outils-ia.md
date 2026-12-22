# Outils IA

[← README](../README.md)

Claude Code et opencode : la passerelle LiteLLM, les serveurs MCP, ta config et les garde-fous. Le dépôt de contexte (mémoire, skills, revue, casquettes) a sa page : [Brain](brain.md) ; l'interface locale : [Cockpit](cockpit.md).

**Dans cette page**

- [Passerelle LiteLLM](#passerelle-litellm) : modèles, plusieurs comptes, coûts d'opencode, cache de prompt
- [Bedrock](#bedrock) et [modèle local](#modèle-local-lm-studio-ollama) : les autres passerelles
- [Serveurs MCP](#serveurs-mcp) : reprendre l'existant, en déclarer un, jetons
- [Ta config Claude Code](#ta-config-claude-code-claudemd-skills) : ce qui reste sur ton Mac
- [Garde-fous](#garde-fous) : ce que les agents n'ont pas le droit de faire, et leur propre jeton git

## Passerelle LiteLLM

Un compte `litellm` contient l'adresse de la passerelle, **sans `/v1`** et **en `https://`**, et ta clé personnelle. `http://` n'est accepté que pour une passerelle sur ton Mac (`localhost`, `127.0.0.1`, `[::1]`) : ailleurs, la clé circulerait en clair. La même règle vaut pour `dotfiles mcp add --url`. Claude Code et opencode le partagent : le premier `dotfiles tool add` le crée, le second le réutilise. Tu peux avoir **plusieurs comptes** (voir plus bas : lequel sert où).

- **Claude Code** découvre seul les modèles de la passerelle : ils apparaissent dans `/model`. La fonction `claude()` passe à chaque lancement l'adresse et l'`apiKeyHelper` du compte choisi pour le dossier (`--settings`) ; l'`apiKeyHelper` lit la clé dans le trousseau toutes les 5 minutes. Trousseau verrouillé en cours de session → `secret unlock`.
- **opencode** a besoin de la liste des modèles à déclarer : `dotfiles tool add` te la propose. La fonction `opencode()` lui passe la clé et la configuration du compte choisi, pour ce seul lancement.
- Les **modèles** (`models`) et le **modèle par défaut** (`model`) appartiennent au compte, pas à l'outil : Claude Code et opencode partagent le même. `small_model`, `input_limit` et `cache` restent sur l'outil.

### Choisir les modèles

```bash
dotfiles models                                     # ce que propose la passerelle
dotfiles set account litellm models "modele-a,modele-b"
dotfiles set account litellm model modele-b         # modèle par défaut ; "" = choisir avec /model
dotfiles set account litellm url https://nouvelle-adresse
```

`dotfiles set tool … model|models` reste accepté : sur un compte LiteLLM, il écrit sur le compte. Une config plus ancienne, où ces champs sont sur l'outil, est migrée au prochain `dotfiles apply` (si le compte a déjà une valeur différente, il la garde et le dit).

### Plusieurs comptes : lequel sert où

Le compte est choisi **à chaque lancement** de `claude` et d'`opencode`, par `dotfiles-gateway`, dans cet ordre :

1. `DOTFILES_GATEWAY=<compte>` (une seule commande) ;
2. la `passerelle` de la casquette du dossier, ou son seul compte LiteLLM ;
3. le compte par défaut (`dotfiles ia default`), qui est un compte `commun` ;
4. le compte configuré pour l'outil, un simple repli. `dotfiles tool add` le choisit seul (un seul compte IA, ou celui des étapes 2 et 3) et ne le demande que s'il n'y a aucun compte IA ou plusieurs sans rien pour trancher.

**Filtre strict.** Un compte est autorisé si sa casquette est celle du dossier, ou s'il est `commun`. Un compte pro ne sert donc jamais dans un dossier perso, même avec `DOTFILES_GATEWAY` (refusé), et `dotfiles-api-key` refuse de livrer sa clé. Hors dossier de casquette (`~/Downloads`), seuls les comptes `commun` servent. Sans le module brain, il n'y a pas de casquettes : changement de compte possible, pas de filtre.

```bash
dotfiles ia                    # comptes IA : ● celui utilisé ici, le défaut, ceux interdits ici
dotfiles ia use litellm-pro    # dans un dossier pro : passerelle de la casquette (casquettes.toml)
dotfiles ia default litellm    # compte des dossiers sans passerelle (un compte commun) ; "" = retirer
DOTFILES_GATEWAY=bedrock claude
```

- **Sans compte autorisé**, `claude` démarre quand même (sans passerelle, avec un avertissement) ; `opencode` refuse de démarrer, car il enverrait ses requêtes sans clé. Un `DOTFILES_GATEWAY` refusé n'est jamais contourné.
- **Réglages globaux** (`~/.claude/settings.json`, `~/.config/opencode/opencode.json`) : seulement le défaut `commun`, ou, sans casquettes, le compte de l'outil. Un compte de casquette n'y est jamais écrit. L'extension d'éditeur et l'appli de bureau ne lisent que ces réglages : seul le terminal profite du choix par dossier.
- **opencode** démarre avec `--standalone` (un serveur privé par session, donc une clé par session ; seulement pour l'interface, `run` et `mini`) : il n'y a plus de service d'arrière-plan partagé ni de `opencode service restart`. Le compte d'une casquette y arrive en configuration en ligne (`OPENCODE_CONFIG_CONTENT`, fournisseur `litellm-<compte>`) ; la base des sessions reste commune.
- `dotfiles models` et `dotfiles cache-test` prennent le compte utilisé dans le dossier courant ; `dotfiles doctor` le rappelle.

### Réduire les coûts d'opencode (facultatif)

Rien n'est activé par défaut. Chaque option se pose et se retire seule (`""` = retirer) :

```bash
dotfiles set tool opencode small_model modele-leger   # sous-agent explore (lecture, recherche) sur un modèle moins cher
dotfiles set tool opencode input_limit 120000         # compacte la conversation plus tôt (défaut d'opencode : 200 000)
dotfiles set tool opencode profile econome            # compaction, sorties d'outils réduites, 50 étapes max par tour
```

- **Le modèle par défaut** reste le premier levier : garde un modèle moyen, et passe au plus cher avec `/model` quand c'est utile.
- **`small_model`** doit faire partie de `models`. Les autres agents gardent le modèle de la session.
- **`input_limit`** : tout l'historique est renvoyé au modèle à chaque tour, donc un contexte plus court coûte moins cher, mais le modèle oublie plus vite les détails anciens.
- **`econome`** (`profiles/opencode/econome.json`) : 15 000 tokens gardés à la compaction, 500 lignes ou 20 Ko par sortie d'outil, et un tour d'agent arrêté après 50 étapes (il résume alors ce qu'il a fait).

Retirer une option ou changer de profil enlève de `opencode.json` ce que dotfiles y avait mis, sauf les valeurs que tu as modifiées à la main.

### Cache de prompt

À chaque étape, opencode renvoie tout l'historique. Avec le cache, les tokens déjà envoyés sont facturés beaucoup moins cher. Derrière LiteLLM, opencode ne le demande pas de lui-même pour les modèles Claude :

```bash
dotfiles cache-test                        # la passerelle applique-t-elle le cache ? (2 petits appels payants)
dotfiles set tool opencode cache on        # opencode marque ses requêtes pour le cache (modèles Claude)
dotfiles set tool opencode cache ""        # désactiver
```

Pour mesurer l'effet, compare la consommation de ta clé LiteLLM sur des sessions comparables, avec et sans. L'écriture en cache coûte un peu plus cher qu'une lecture normale (×1,25 chez Anthropic) : le gain vient des étapes suivantes.

## Bedrock

Un compte `bedrock` contient ta clé d'API Bedrock (jeton porteur) et une région (`eu-west-3` par défaut). Il sert comme un compte LiteLLM : passerelle d'une casquette, compte par défaut, `DOTFILES_GATEWAY`.

```bash
dotfiles account add --type bedrock                         # nom, région, puis la clé à l'invite masquée
dotfiles tool add claude-code                               # choisis ce compte ; région et modèle de l'outil
dotfiles set tool claude-code model <id-de-modèle-bedrock>  # ex. un profil d'inférence eu.anthropic.…
```

- **Claude Code** reçoit la clé dans son environnement et la retire de celui des commandes de l'agent ([Sécurité](securite.md#outils-ia)).
- **opencode** utilise le fournisseur `amazon-bedrock` ; le modèle s'écrit avec ou sans le préfixe `amazon-bedrock/`.
- La **région** et le **modèle** sont ceux de l'outil (`dotfiles set tool <outil> region|model …`) quand le compte est celui de l'outil ; sinon la région du compte.

## Modèle local (LM Studio, Ollama)

Un modèle local (LM Studio, Ollama) est un compte `litellm` à une adresse de ton Mac ([ADR 0018](adr/0018-modele-local.md)) : `dotfiles account add --type litellm`, adresse `http://127.0.0.1:1234` (LM Studio) ou `http://127.0.0.1:11434` (Ollama), **clé facultative** (vide : rien au trousseau). Déclare ses modèles (`dotfiles set account lmstudio models qwen3-coder`) et la **taille de contexte chargée** (`dotfiles set account lmstudio context 32768`) : opencode reçoit cette limite telle quelle et compacte à temps. opencode l'affiche « Local » ; `cache` et `small_model` n'y servent pas et sont ignorés. Si le serveur ne répond pas au lancement, opencode et claude le disent, avec la commande qui le démarre (dotfiles ne le lance pas lui-même). Une session n'utilise qu'un compte : pour la passerelle pro dans un terminal et le modèle local dans un autre, `DOTFILES_GATEWAY=lmstudio opencode`.

## Serveurs MCP

Une seule liste, dans ta config locale, génère les serveurs de **Claude Code** (`~/.claude.json`) et d'**opencode** (`mcp.servers` de `opencode.json`, s'il est configuré). Les jetons restent dans le trousseau et la liste suit l'export : sur un autre Mac, `dotfiles import` remet tout en place et ne te demande que les jetons.

### Reprendre ce que tu as déjà configuré

Si tes serveurs sont déjà déclarés à la main, avec des jetons en clair :

```bash
dotfiles mcp adopt
```

Pour chaque serveur trouvé dans Claude Code ou opencode, dotfiles montre ce qu'il va faire et te demande ton accord :

- les variables dont le nom évoque un jeton (`*KEY*`, `*TOKEN*`, `*SECRET*`, `*PASSWORD*`…) ou dont la valeur ressemble à un jeton vont dans le trousseau ; les autres (`FLUX_API_URL`…) restent dans ta config ;
- un en-tête d'authentification (`x-mcp-token`, `Authorization: Bearer …`), qu'il soit dans `headers` ou dans les arguments de `mcp-remote`, va dans le trousseau ;
- un jeton passé directement en argument n'est pas repris : déclare ce serveur à la main.

Ensuite, dotfiles cherche les copies qui contiennent encore ces jetons (sauvegardes de `~/.claude.json` par exemple) et propose de les supprimer. **Ces jetons ont été en clair : renouvelle-les**, puis `secret set mcp-<serveur> --expires AAAA-MM-JJ`.

### Déclarer un serveur

```bash
# Lancé par une commande, avec variables et jeton (ex. flux)
dotfiles mcp add flux --var MCP_MODE=stdio --var FLUX_API_URL=https://flux.example.com \
  --secret FLUX_API_KEY -- npx -y flux-mcp

# Distant, jeton dans un en-tête (ex. grille)
dotfiles mcp add grille --url https://grille.example.com/mcp/<id> --header x-mcp-token

# Distant, connexion OAuth dans l'outil
dotfiles mcp add docs --url https://mcp.example/mcp

dotfiles mcp list
```

### Comment le jeton arrive au serveur

- **Serveur lancé par une commande** : la config des outils contient `dotfiles-secret-exec FLUX_API_KEY=mcp-flux -- npx -y flux-mcp`. Au démarrage du serveur, ce lanceur lit le jeton dans le trousseau, le place dans la variable, puis cède la place à la commande.
- **Serveur distant à en-tête** : il est lancé par `mcp-remote` (via `npx`), avec l'en-tête `x-mcp-token:${DOTFILES_MCP_HEADER}` ; le lanceur fournit la variable, `mcp-remote` l'insère dans l'en-tête. Le jeton n'apparaît ni dans les configs, ni dans la liste des processus. `mcp-remote` reçoit le jeton : sa version est donc épinglée (`DOTFILES_MCP_REMOTE` dans `common.sh`), jamais « la dernière publiée ». Pour la monter, lis son changelog, change la constante, puis `dotfiles regen`.
- **Trousseau verrouillé** : le serveur ne démarre pas. `secret unlock`, puis relance-le (`/mcp` dans Claude Code).

### Ce qui est géré, ce qui ne l'est pas

- Les serveurs ajoutés autrement (`claude mcp add`, ou à la main dans opencode) ne sont jamais touchés, tant que tu ne les reprends pas avec `adopt`.
- Un serveur retiré de dotfiles disparaît des deux outils, sauf si tu l'as modifié à la main entre-temps.
- Les serveurs propres à un projet (`.mcp.json` d'un dépôt) restent l'affaire du projet.

## Ta config Claude Code (CLAUDE.md, skills…)

Elle reste sur ton Mac, dans `~/.claude`, et voyage dans l'export (`dotfiles export`) : `CLAUDE.md`, `settings.json`, `keybindings.json`, `skills/`, `commands/`, `agents/`, `hooks/` et `output-styles/`. Rien de tout ça n'entre dans le dépôt. Détails : [Réinstallation](commandes.md#réinstallation).

Les skills que tu gères avec dotfiles (par portée : commun, casquette, projet) vivent dans le dépôt de contexte et sont liées dans `~/.claude/skills` et dans les dossiers de skills du projet courant. Celles que tu poses à la main restent à toi, et dotfiles ne les change pas : [Brain](brain.md) explique les portées, les commandes sont dans [Commandes](commandes.md) (`dotfiles brain skills`), et le cockpit les gère aussi ([Cockpit](cockpit.md)).

## Garde-fous

**Le vrai levier est un jeton réduit** : `dotfiles account agent <compte>` donne aux agents leur propre jeton git (dépôts choisis, lecture seule…), utilisé par git, `gh` et `glab` quand la commande vient d'un agent (Claude Code, opencode, Gemini CLI, Cursor, Codex, Copilot CLI). Voir [Sécurité](securite.md#agents-ia). Les interdictions ci-dessous portent sur le texte des commandes et restent contournables.

Claude Code et opencode reçoivent les mêmes interdictions : lancer `security`, `secret`, `git credential`, `dotfiles-git-credential`, `docker-credential-dotfiles`, `dotfiles-secret-exec` (l'agent ne peut donc pas lancer lui-même le lanceur des serveurs MCP) ou `dotfiles-ssh-askpass`, et lire `.env`, `~/.ssh`, `~/.aws`, les jetons de `gh` / `glab`, le trousseau, les fichiers `.pem` et `.key`, `~/.npmrc`, `~/.netrc`, `~/.pypirc`, `~/.kube`, les clés enregistrées par opencode (`~/.local/share/opencode/auth.json`) et les sauvegardes de `~/.docker/config.json` faites par dotfiles. Si cette sauvegarde contient d'anciens identifiants Docker, `dotfiles regen` le signale : supprime-la toi-même. Pour opencode, ces règles sont placées en fin de liste dans `~/.config/opencode/opencode.json` : elles l'emportent sur tes propres règles, qui sont gardées. S'y ajoutent `dotfiles-api-key`, `gh auth token` et `gh auth git-credential` ; pour opencode, aussi `env`, `printenv` et toute commande qui nomme la variable de la clé. Ces règles restent contournables (par exemple avec `bash -c`) : voir [Sécurité](securite.md), qui détaille aussi où vit la clé de la passerelle.

Les agents ne peuvent pas non plus **modifier** ce qui protège tes jetons ou ce qui s'exécute hors de leur session : le code de dotfiles (`~/.local/bin`, `~/.local/lib/dotfiles`), ses réglages et ses clés de confiance (`~/.config/dotfiles`, `~/.config/chezmoi`), la config des agents (`~/.claude/settings.json`, `~/.claude.json`, `~/.config/opencode`), le shell (`~/.zshrc`, `~/.zshenv`, `~/.zprofile`, `~/.zlogin`, `~/.config/zsh`), git (`~/.gitconfig`, `~/.config/git`), mise (`~/.config/mise`), `~/.ssh` et `~/Library/LaunchAgents`. Ces règles portent sur les outils d'édition des agents ; une écriture par une commande du shell (`cat >> ~/.zshrc`) n'est pas arrêtée. La sandbox de Claude Code, qui limite les écritures et le réseau du shell, a été étudiée (recherche) ; le profil qui l'active attend un essai sur un vrai Mac. `dotfiles doctor`, `dotfiles status` et la barre des menus signalent un fichier de `~/.local/bin` ou `~/.local/lib/dotfiles` qui diffère du dépôt.

Pour opencode, chaque interdiction est aussi posée en **policy** (`experimental.policies` de `~/.config/opencode/opencode.json`). Une permission peut être levée par l'`opencode.json` d'un projet, car la config la plus proche l'emporte ; une policy globale ne peut pas l'être : un dépôt cloné ne peut donc pas retirer les garde-fous. Tes propres policies sont gardées, devant celles de dotfiles.
