# Personnaliser sans toucher au dépôt

[← README](../README.md)

Tes réglages restent sur ton Mac et ne sont jamais écrasés par une mise à jour.

| Besoin | Où |
|---|---|
| Comptes, passerelle, modèles, langages | `dotfiles …` (écrit dans ton `~/.config/chezmoi/chezmoi.toml`) |
| Alias et réglages zsh perso | `~/.zshrc.local` |
| Réglages git perso | `~/.gitconfig.local` |
| Désactiver le mode paranoïaque de mise | `mise_paranoid = false` dans la section `[data]` de `chezmoi.toml` |
| Édition directe de ta config | `chezmoi edit-config`, puis `chezmoi apply` |

## L'invite (starship)

L'invite commence par la **casquette du dossier** (module brain : `■ pro`, `▲ mission-b`, `◆ commun` hors de tout compte, avec son symbole et sa couleur), puis le dossier à partir du compte (`github-perso/projet/src` : le compte actif se lit en tête), la branche et l'état git, la durée d'une commande longue, le code d'une commande en échec (`✗ 1`) et les langages d'un projet qui les déclare (`package.json`, `pyproject.toml`…), par leur symbole seul : lire leur version lancerait le programme à chaque invite (la version : `dotfiles ici`).

Ses symboles s'affichent avec **n'importe quelle police**, celle du Terminal comprise (`⎇` pour la branche). Pour des symboles plus riches, une police « Nerd » est proposée, jamais imposée :

1. `dotfiles app add font-jetbrains-mono-nerd-font --cask` (ou une autre police Nerd de Homebrew) ;
2. choisis-la dans les réglages de ton terminal (Terminal : Réglages › Profils › Texte) ;
3. ajoute `export DOTFILES_NERD_FONT=1` à `~/.zshrc.local`, puis ouvre un nouveau terminal.

Sans l'étape 2, les symboles s'affichent en cases vides : retire la ligne de l'étape 3 pour revenir aux symboles lisibles partout.

**Habillage du Terminal** (facultatif) : `dotfiles pref add terminal.habillage auto` (ou `clair`, `sombre`) importe deux profils aux 16 couleurs de la charte et choisit celui qui suit l'apparence de macOS. Le CLI, l'invite, fzf et `ls` gardent leurs couleurs de base et prennent ces teintes ; delta choisit seul son thème clair ou sombre. `dotfiles pref add terminal.habillage non` revient au profil Basique.
