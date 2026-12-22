# ADR 0007 — Comptes IA multiples, filtrés par casquette

- Statut : accepté
- Date : 2026-12-14
- Complète : [ADR 0002](0002-config-agents-ia.md) (config des agents IA) et [ADR 0004](0004-casquettes-et-acces.md) (casquettes)
- Modifie : [ADR 0003](0003-modules-brain-cockpit.md) § 5 (limites du plugin opencode)

## Contexte

- Un seul compte LiteLLM était écrit dans les réglages globaux de Claude Code et d'opencode : impossible d'en avoir deux, ni de garantir qu'un compte pro ne serve pas dans un dossier perso.
- opencode v2 passait par un service d'arrière-plan unique, qui garde l'environnement de son démarrage : une seule clé pour toutes les sessions, relancée à la main (`opencode service restart`) après un changement de clé ou de compte.
- `url`, `models` et `model` étaient portés par l'outil alors qu'ils décrivent la passerelle.

## Décision

### 1. Le compte est résolu à chaque lancement

`dotfiles-gateway <outil>` donne le compte, dans cet ordre : `DOTFILES_GATEWAY` ; la `passerelle` de la casquette du dossier, ou son seul compte LiteLLM ; le défaut commun (`dotfiles ia default`) ; le compte configuré pour l'outil. Les fonctions `claude()` et `opencode()` (générées dans `tools.zsh`) l'appellent à chaque lancement.

### 2. Filtre strict

Un compte est autorisé si sa casquette (`casquette_owner`) est celle du dossier (`casquette_here`), ou s'il est `commun`. Hors dossier de casquette, seuls les comptes `commun` servent. Le filtre est appliqué par le résolveur **et** par `dotfiles-api-key` : un compte refusé n'est jamais lancé, et sa clé n'est pas livrée. Un `DOTFILES_GATEWAY` refusé n'est jamais contourné. Sans le module brain, il n'y a pas de casquettes, donc pas de filtre.

### 3. Réglages globaux : le défaut commun seulement

`~/.claude/settings.json` et `~/.config/opencode/opencode.json` ne reçoivent que le compte par défaut (un compte `commun`), ou, sans casquettes, le compte de l'outil. Un compte de casquette n'y est jamais écrit. Les `policies` d'opencode ne servent pas au filtre : la config globale l'emporte sur celle du projet.

### 4. Données : le compte porte url, models et model

`models` et `model` passent de l'outil au compte LiteLLM ; l'outil garde `profile`, `small_model`, `input_limit` et `cache`. `dotfiles apply` migre les anciennes configs (le compte garde sa valeur s'il en a déjà une différente, et le dit). `dotfiles set tool … model|models` redirige vers le compte.

### 5. Claude Code et opencode

- **Claude Code** : `--settings '{apiKeyHelper, env.ANTHROPIC_BASE_URL}'` pour le compte résolu ; Bedrock par un sous-shell qui ne vit que le temps de `claude`. Sans compte autorisé, `claude` démarre quand même (avec un avertissement) : son propre compte Anthropic reste possible.
- **opencode** : `--standalone` (interface, `run`, `mini`) avec la clé du compte et sa config en ligne (`OPENCODE_CONFIG_CONTENT`, fournisseur `litellm-<compte>` ; la config en ligne passe après le fichier global). Il **refuse** de démarrer sans compte autorisé : sans clé, il enverrait ses requêtes sans en-tête `Authorization`. Les autres sous-commandes (`models`, `session`…) passent telles quelles.
- Le service d'arrière-plan partagé n'est plus utilisé : `dotfiles-opencode-service`, la relance proposée par `dotfiles update` et le suivi du chargement du plugin disparaissent. La revue de fin de session (`run_agent`) suit le même principe.

### 6. Commandes

`dotfiles ia` (liste, ● actif, comptes interdits ici), `dotfiles ia use <compte>` (passerelle de la casquette du dossier ; hors casquette : le défaut), `dotfiles ia default <compte|"">`. Pas d'option par outil : la passerelle est par casquette. `dotfiles models`, `cache-test` et `doctor` suivent le compte résolu.

## Limites

- Les casquettes ne marchent qu'avec le module brain.
- L'extension d'éditeur, l'appli de bureau et le web s'attachent au service partagé, sans clé : seul le terminal passe par `--standalone`, et seul le défaut commun est visible des autres.
- La base `opencode.db` n'est pas séparée par casquette.
- Non vérifié en conditions réelles : la TUI complète avec `OPENCODE_CONFIG_CONTENT` (seuls `opencode debug config` et `run` l'ont été) et l'écriture simultanée dans la base par plusieurs sessions longues.

## Conséquences

- Coût par lancement : un `dotfiles-gateway` (environ 90 à 120 ms mesurés), puis `dotfiles-api-key` pour LiteLLM.
- Tests orientés comportement : un faux `claude` et un faux `opencode` notent ce qu'ils reçoivent (arguments, drapeaux, empreinte de la clé, config en ligne), et les parcours lancent les vraies fonctions générées au lieu de chercher du texte dans `tools.zsh`.
