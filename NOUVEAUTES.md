# Nouveautés

Ce qui change pour toi, version par version, la plus récente en haut. `dotfiles update` affiche les lignes ajoutées depuis ta version, et la barre des menus les reprend sous « dotfiles : N nouveautés ».

Pour contribuer : une ligne par changement que tu verrais (commande, message, comportement), écrite pour l'utilisateur, sous la date du jour (`## jj/mm/aaaa`, créée si besoin). Rien pour une correction interne ou un test.

## 23/12/2026
- Coloration des commandes : les options valides de git ne sortent plus en rouge (ex. `git push origin main --force-with-lease`). git est coloré comme les autres commandes, et la saisie est plus fluide dans les gros dépôts. Un `exec zsh` (ou un nouveau terminal) suffit.
- Tu as cloné le dépôt public ? `dotfiles update --vers-homebrew` passe à l'installation par Homebrew : la formule est installée, la config la suit, et ton clone reste en place.
- Installé par Homebrew, dotfiles est épinglé : un `brew upgrade` ne le met plus à jour sans aperçu, c'est `dotfiles update` qui s'en charge. Il n'apparaît plus parmi tes outils hors catalogue ni dans les mises à jour Homebrew.
- dotfiles s'installe par Homebrew : `brew install datichb/tap/dotfiles`, puis l'`install.sh` qu'il indique. Ensuite, `dotfiles update` passe par `brew upgrade` (chaque version est vérifiée par son empreinte), montre ce qui change, et `dotfiles update --revenir` remet la version d'avant.

## 22/12/2026
- `dotfiles token renew <compte> --expires AAAA-MM-JJ` marche aussi pour GitHub : la page d'un jeton fine-grained arrive avec cette durée (366 jours au plus) ; pour un jeton classique, la commande te dit quelle date choisir sur la page. Avant, la date était ignorée.
- `dotfiles doctor` ne dit plus « réponse inattendue (500) » : un serveur en erreur ou une redirection vers une page de connexion (réseau privé, VPN) est nommé tel quel, et le jeton n'est pas mis en cause. « Ancien compte agent pour : … » devient « … : encore un compte agent séparé (ancien format) ».
- dotfiles est public : le code sur [datichb/dotfiles-publication](https://github.com/datichb/dotfiles-publication), la doc sur <https://dotfiles.datiche.fr/>, sous licence MIT. Un collègue l'installe sans jeton (voir « Récupérer dotfiles » du README).
- Hooks husky (`dotfiles hooks activer`) : gitleaks tourne aussi quand `XDG_CONFIG_HOME` est réglé ailleurs que `~/.config`. Le relais est lié là où husky le cherche ; avant, il était ignoré sans rien dire.
- Cockpit plus rapide quand plusieurs propositions attendent : la liste « À relire » n'est plus recalculée à chaque écran tant que rien n'a bougé.

## 21/12/2026
- Modèle local (LM Studio, Ollama) : plus de clé factice à saisir, `dotfiles set account <compte> context 32768` pour sa vraie taille de contexte, étiquette « Local », et un message clair quand le serveur est arrêté.
- Les agents de Gemini CLI, Cursor, Codex et Copilot CLI sont reconnus : ils reçoivent le jeton des agents du compte, et `secret journal` les nomme.
- La clé LiteLLM n'est donnée à Claude Code que pour l'adresse de ta passerelle : un réglage de projet qui la changerait (extension d'éditeur, appli de bureau) est refusé et noté dans `secret journal`.
- `dotfiles brain contexte` montre ce qu'a consommé la dernière revue (tokens, coût estimé) et le total des revues du mois par casquette.
- Nouvelle skill `adr` dans le modèle du dépôt de contexte : « fais l'ADR de ce qu'on vient de décider » rédige l'ADR dans le dépôt du projet, à son format, sur une branche à relire. Pour la recevoir : `dotfiles brain skills update`.
- L'usage des skills versé au dépôt de contexte ne garde plus que le jour, jamais l'heure ; `dotfiles set casquette <nom> usage sans-projet` n'y note plus le nom des projets de cette casquette.
- Revue : après une fusion de la branche du jour (même en squash sur GitHub), la revue suivante repart de la branche principale et ne repropose rien de déjà fusionné.
- `dotfiles hooks activer` active les hooks husky d'un projet sans `npm install` ni rien changer à ce qu'il versionne ; gitleaks tourne aussi dans les projets husky (relais `~/.config/husky/init.sh` posé par dotfiles, qui remplace la recette à copier). `dotfiles hooks` liste les dépôts concernés, `doctor` signale ceux dont les hooks sont inactifs.
- `dotfiles account list` montre le jeton des agents sous son compte, avec son expiration.
- La revue (`/retenir`, fin de session) ne retient plus ce qui est déjà dans la doc du projet, ni l'état des branches et du travail pas encore fusionné : des faits plus courts.
- Cockpit : « Refuser », « Archiver » et « Détacher » sont de vrais boutons (liseré rouge) ; leur confirmation est un bouton rouge plein.
- Cockpit, *À relire* : dans une fenêtre moyenne, la barre « Accepter et fusionner » passe proprement sur deux lignes ; sur petit écran, le détail d'une proposition garde toute la largeur.
- `dotfiles tool list` reste lisible : le nombre de modèles déclarés, la liste avec `--modeles`.
- Avec des casquettes, `dotfiles tool add` ne demande plus la passerelle : chaque dossier prend celle de sa casquette, et le repli est choisi seul (un compte commun d'abord).
- Le jeton réduit des agents IA est rattaché à son compte git : `dotfiles account agent <compte>`. Plus de second compte ni de dossier dans `~/workspace` ; un ancien compte agent est converti à la mise à jour, sans ressaisir le jeton.
- `dotfiles token renew` d'un jeton GitHub fine-grained ouvre une page déjà remplie (nom, durée, droits) : il ne reste qu'à choisir les dépôts.

## 20/12/2026
- `dotfiles brain contexte` chiffre ce qu'une session charge dans ce dossier (mémoire, fiche, skills, serveurs MCP) et ce que la dernière revue a envoyé au modèle.
- `dotfiles update` refuse un commit signé par GitHub qui ne vient pas d'une pull request fusionnée (modification directe sur `main` dans l'interface web, par exemple).
- Cockpit : une tuile « Ce Mac » sur l'accueil montre, en lecture seule, ce que `dotfiles status` te signale (jetons, outils, réglages, export).
- `dotfiles compare <export>` montre ce qui diffère de ce Mac, et `--aligner` ajoute ce qui manque. Avec `dotfiles set brain machines on`, tes Macs partagent leur état par le dépôt de contexte et `status` montre leurs écarts.
- `dotfiles export --chiffre` : l'export est chiffré avec une phrase de passe (age, ajouté au socle) ; `import` et `install.sh --from` le déchiffrent. Le menu rappelle un export de plus de 30 jours ; `dotfiles set export dossier …` choisit où il va.
- `dotfiles incident` : si un jeton a peut-être fuité, tout est verrouillé, puis révoqué et remplacé un par un avec ton accord ([En cas de fuite](docs/incident.md)).
- `dotfiles status` montre ce qui démarre avec ta session : chaque agent de lancement, à quelle app il appartient, et ceux qu'on ne reconnaît pas.
- `dotfiles doctor --rapport` : un diagnostic à coller dans une issue, sans tes comptes, emails ni chemins.
- `dotfiles update` affiche ce qui change pour toi (ce fichier) au lieu de la liste des commits.
- `dotfiles tool add` ne demande plus la passerelle quand ta casquette ou ton compte IA par défaut la choisit.
- Le terminal démarre plus vite : autosuggestions et coloration chargées depuis une copie précompilée, cache de complétion qui ne se refait plus à chaque ouverture, plus de `node --version` à chaque invite dans un projet Node.
- `dotfiles bench` détaille ce que ta config ajoute (démarrage, invite, plugins) ; `--detail` dit ce qui coûte.
- Thème sombre du Terminal : fond anthracite et couleurs plus franches. Tu peux forcer `clair` ou `sombre` avec `dotfiles pref add terminal.habillage …`.
- Après une mise à jour appliquée, le terminal se recharge seul.

## 19/12/2026
- Autant de casquettes que tu veux, chacune avec son symbole et sa couleur (`dotfiles set casquette <nom> symbole|couleur`).
- L'invite montre la casquette du dossier ; `dotfiles ici` résume casquette, trousseau, compte git et compte IA du dossier.
- Nouvelles commandes : `dotfiles pref` (réglages macOS déclarés), `dotfiles token renew`, `dotfiles uninstall`, complétion avec Tab pour `dotfiles` et `secret`.
