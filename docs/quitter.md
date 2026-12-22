# Quitter dotfiles

[← README](../README.md)

`dotfiles uninstall` retire dotfiles de ce Mac, étape par étape. Il demande d'abord ton accord, puis propose un export de ta config (sans aucun jeton) pour réinstaller plus tard.

| Étape | Ce qui part | Ce qui reste |
|---|---|---|
| Modules | brain (liens, hook, plugin opencode ; il propose de remettre les jetons des casquettes dans un seul trousseau) et cockpit | le dépôt de contexte, son clone du cockpit |
| Barre des menus | l'agent de lancement et le plugin SwiftBar | SwiftBar (`brew uninstall --cask swiftbar`) |
| Claude Code, opencode | ce que dotfiles a posé dans leurs réglages (interdictions, policies, passerelle, serveurs MCP), seulement si tu ne l'as pas modifié depuis | tes propres réglages et serveurs ; les sauvegardes d'origine `*.dotfiles-bak` |
| Docker | l'assistant d'identifiants `dotfiles` de `~/.docker/config.json` | le reste de ce fichier |
| Git et shell | `~/.gitconfig`, `~/.zshrc`, `~/.zshenv`, les hooks git, les fichiers générés, les commandes de `~/.local/bin` ; les versions d'avant l'installation reviennent (copies d'`install.sh` dans `~/.dotfiles-backup`) | `~/.dotfiles-backup`, tes dépôts |
| Jetons | rien, sauf avec `--avec-jetons` : trousseaux `work-secrets` et `secrets-*`, clés `~/.ssh/dotfiles-sign-*`, après avoir tapé « supprimer » | les jetons chez les hébergeurs : révoque-les là-bas si tu n'en as plus besoin |

Restent aussi Homebrew, tes outils et tes apps, le dépôt de dotfiles lui-même et ta config `~/.config/chezmoi/chezmoi.toml`. À la fin, la commande liste tout ce qui reste.

**Après** : ouvre un nouveau terminal. git, Docker, Claude Code et opencode marchent sans dotfiles, avec leurs réglages à toi. Pour réinstaller : `./install.sh`, ou `./install.sh --from <export>`.

**Quitter une casquette** (départ d'une entreprise), sans quitter dotfiles : `dotfiles casquette quitter <nom>` ([ADR 0011](adr/0011-quitter-une-casquette.md)).
