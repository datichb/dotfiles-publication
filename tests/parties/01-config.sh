# shellcheck shell=bash
# Partie « config » de tests/run.sh : config du Mac : comptes, git, outils IA, langages, robustesse.
# Chargée par run.sh, qui fournit check, journey, new_mac et les autres fonctions communes (ADR 0008).

part_config() {
  new_mac
# ═══ Comptes, jetons et git ══════════════════════════════════════════════════
journey "J'ajoute mes comptes"
printf 'gitlab\ngitlab.entreprise.example\njdupont\n\nJean Dupont\n  jean.dupont@entreprise.example \r\nglpat-AAA\nglpat-AAA\n2027-03-01\n' | dotfiles account add >/dev/null 2>&1   # email collé avec des espaces
printf 'github\n\njdupont-dev\ngithub-perso\n\njean@perso.example\nghp_PERSO\nghp_PERSO\n2027-01-15\n' | dotfiles account add >/dev/null 2>&1
printf 'github\n\nautre-login\ngithub-asso\n\njean@asso.example\nghp_ASSO\nghp_ASSO\n\n' | dotfiles account add >/dev/null 2>&1
printf 'bedrock\neu-west-3\nABSKbedrock+key/1=\nABSKbedrock+key/1=\n%s\n' "$(date_plus 5)" | dotfiles account add --type bedrock >/dev/null 2>&1
check "4 comptes créés, avec les valeurs par défaut proposées" \
  '[ "$(dotfiles account list | tail -n +4 | wc -l)" = 4 ]' \
  'grep -q "name = \"gitlab-jdupont\"" "$cfg"' \
  '[ "$(grep -c "fullname = \"Jean Dupont\"" "$cfg")" = 3 ]' \
  '[ "$(secret get bedrock)" = "ABSKbedrock+key/1=" ]'
check "un dossier par compte git, aucun pour Bedrock" \
  '[ -d "$HOME/workspace/gitlab-jdupont" ] && [ -d "$HOME/workspace/github-perso" ] && [ ! -d "$HOME/workspace/bedrock" ]'
check "saisies : doublon et nom-adresse refusés, espaces collés retirés, refus d’email expliqué" \
  '! printf "github\n\nx\ngithub-perso\n" | dotfiles account add >/dev/null 2>&1' \
  'printf "github\n\njd\nhttps://x.example\nJ D\nj@d.example\n" | dotfiles account add 2>&1 | grep -q "c.est une adresse"' \
  'grep -q "^email = \"jean.dupont@entreprise.example\"$" "$cfg"' \
  'printf "github\n\njd\ngithub-e\nJ D\njean.du pont@mon-entreprise.example\n" | dotfiles account add 2>&1 | grep -q "il contient un espace"' \
  'printf "github\n\njd\ngithub-e\nJ D\njean.dupont-x.mon-entreprise.example\n" | dotfiles account add 2>&1 | grep -q "il manque le @"'
printf 'glpat-NOUVEAU \r\n glpat-NOUVEAU\n2027-06-01\n' | secret set gitlab-jdupont >/dev/null 2>&1   # espaces collés
check "renouveler un jeton le remplace, sans doublon (régression)" \
  '[ "$(secret get gitlab-jdupont)" = glpat-NOUVEAU ]' \
  '[ "$(ls "$HOME/.mock-kc" | grep -c gitlab-jdupont)" = 1 ]'
printf 'glpat-AAA\nglpat-AAA\n2027-03-01\n' | secret set gitlab-jdupont --login jdupont >/dev/null 2>&1

journey "Git choisit le bon compte selon le dossier"
mkdir -p "$HOME/workspace/github-asso/a/b"
check "identifiants HTTPS du compte du dossier" \
  '[ "$(cred "$HOME/workspace/github-perso" github.com)" = ghp_PERSO ]' \
  '[ "$(cred "$HOME/workspace/github-asso/a/b" github.com)" = ghp_ASSO ]' \
  '[ -z "$(cred "$HOME" github.com)" ]' \
  '[ "$(cred "$HOME" gitlab.entreprise.example)" = glpat-AAA ]' \
  '[ -z "$(cred "$HOME/workspace/github-perso" example.com)" ]'
git init -q "$HOME/workspace/github-perso/projet"; git init -q "$HOME/workspace/gitlab-jdupont/app"; git init -q "$T/ailleurs"
check "nom et email du compte du dossier, aucun ailleurs" \
  '[ "$(git -C "$HOME/workspace/github-perso/projet" config user.email)" = jean@perso.example ]' \
  '[ "$(git -C "$HOME/workspace/gitlab-jdupont/app" config user.email)" = jean.dupont@entreprise.example ]' \
  '[ -z "$(git -C "$T/ailleurs" config user.email)" ]'
(cd "$HOME/workspace/github-perso/projet" && echo hi > f && git add f && git -c core.pager=cat commit -qm init >/dev/null 2>&1)
printf '#!/bin/sh\necho LOCAL_HOOK > "%s/hook-ran"\n' "$T" > "$HOME/workspace/github-perso/projet/.git/hooks/pre-commit"
chmod +x "$HOME/workspace/github-perso/projet/.git/hooks/pre-commit"
(cd "$HOME/workspace/github-perso/projet" && echo 2 >> f && git commit -qam two >/dev/null 2>&1)
check "commiter fonctionne, hooks globaux et hooks du dépôt" \
  '[ "$(git -C "$HOME/workspace/github-perso/projet" log -1 --format=%ae)" = jean@perso.example ]' \
  '[ -f "$T/hook-ran" ]'
check "dotfiles which donne le compte du dossier" \
  '[ "$(cd "$HOME/workspace/github-asso" && dotfiles which --type github | cut -f1)" = github-asso ]'

journey "Un agent IA reçoit le jeton de ses agents, rattaché à mon compte, pas le mien (#179, ADR 0016)"
pdir="$HOME/workspace/github-perso"
check "refus : un compte qui n'est pas git, un compte inconnu, un nom de compte réservé, l'ancien champ" \
  '! printf "x\nx\n\n" | dotfiles account agent bedrock >/dev/null 2>&1' \
  '! printf "x\nx\n\n" | dotfiles account agent inconnu >/dev/null 2>&1' \
  '! printf "github\n\nx\nx--agent\n\nx@x.example\nghp_X\nghp_X\n\n" | dotfiles account add >/dev/null 2>&1' \
  'o="$(dotfiles set account github-perso agent_account github-asso 2>&1)"; [ $? != 0 ] && has "$o" "dotfiles account agent github-perso"' \
  '! grep -q "^agent" "$cfg"'
check "sans jeton pour les agents, un agent garde le comportement actuel" \
  '[ "$(DOTFILES_AGENT=opencode cred "$pdir" github.com)" = ghp_PERSO ]'
printf 'ghp_AGENT\nghp_AGENT\n2027-02-01\n' | dotfiles account agent github-perso >/dev/null 2>&1
check "le jeton des agents est rangé avec le compte : aucun second compte, aucun dossier" \
  'grep -q "^agent = \"on\"$" "$cfg"' '[ "$(secret get github-perso--agent)" = ghp_AGENT ]' \
  '! grep -q "github-perso--agent" "$cfg"' '[ ! -e "$HOME/workspace/github-perso--agent" ]' \
  '[ "$(dotfiles account list --json | jq "[.[] | select(.name | test(\"agent\"))] | length")" = 0 ]'
check "un humain garde le jeton principal, git comme dotfiles which" \
  '[ "$(cred "$pdir" github.com)" = ghp_PERSO ]' \
  '[ "$(cd "$pdir" && dotfiles which --type github --caller | cut -f1)" = github-perso ]' \
  '[ "$(cd "$pdir" && DOTFILES_AGENT="x;y" dotfiles which --type github --caller | cut -f1)" = github-perso ]'
check "opencode, Claude Code, Gemini CLI, Cursor, Codex et Copilot CLI (leurs marqueurs, #180) reçoivent le jeton des agents, même login et même dossier" \
  '[ "$(DOTFILES_AGENT=opencode cred "$pdir" github.com)" = ghp_AGENT ]' \
  '[ "$(CLAUDECODE=1 cred "$pdir" github.com)" = ghp_AGENT ]' \
  '[ "$(GEMINI_CLI=1 cred "$pdir" github.com)" = ghp_AGENT ] && [ "$(CURSOR_AGENT=1 cred "$pdir" github.com)" = ghp_AGENT ]' \
  '[ "$(CODEX_THREAD_ID=t1 cred "$pdir" github.com)" = ghp_AGENT ] && [ "$(COPILOT_AGENT_SESSION_ID=s1 cred "$pdir" github.com)" = ghp_AGENT ]' \
  '[ "$(GEMINI_CLI=0 cred "$pdir" github.com)" = ghp_PERSO ] && [ "$(CURSOR_AGENT= cred "$pdir" github.com)" = ghp_PERSO ]' \
  '[ "$(cd "$pdir" && DOTFILES_AGENT=opencode dotfiles which --type github --caller | cut -f1)" = github-perso--agent ]' \
  '[ "$(cd "$pdir" && DOTFILES_AGENT=opencode dotfiles which --type github --caller | cut -f4)" = "$(cd "$pdir" && dotfiles which --type github | cut -f4)" ]'
check "un compte sans jeton pour ses agents ne change pas, même pour un agent" \
  '[ "$(DOTFILES_AGENT=opencode cred "$HOME/workspace/gitlab-jdupont" gitlab.entreprise.example)" = glpat-AAA ]' \
  '[ "$(cd "$HOME/workspace/gitlab-jdupont" && CLAUDECODE=1 dotfiles which --type gitlab --caller | cut -f1)" = gitlab-jdupont ]'
check "son expiration se suit comme celle du compte : status, account list (une ligne sous le compte)" \
  'st; [ "$(js ".tokens[] | select(.name == \"github-perso--agent\") | .expires")" = 2027-02-01 ]' \
  'o="$(cd "$pdir" && dotfiles ici 2>&1)"; has "$o" "les agents reçoivent leur propre jeton (github-perso--agent"' \
  'dotfiles account list | grep -q "↳ agents .*github-perso--agent .*2027-02-01"' \
  '[ "$(dotfiles account list --json | jq -r ".[] | select(.name == \"github-perso\") | .agent_token.expires")" = 2027-02-01 ]' \
  '[ "$(dotfiles account list --json | jq -r ".[] | select(.name == \"gitlab-jdupont\") | .agent_token")" = null ]'
# gh / glab : programmes dans ~/.local/bin (enveloppes), lancés sans aucun zshrc ; de faux gh et glab, derrière elles
# dans le PATH, montrent le jeton reçu
mkdir -p "$T/fakebin"
printf '#!/bin/sh\n[ "$1" = cfg ] && { echo "cfg:${GH_CONFIG_DIR:-}|${XDG_DATA_HOME:-}"; exit; }\necho "gh:${GH_TOKEN:-}${GH_ENTERPRISE_TOKEN:-}"\n' > "$T/fakebin/gh"
printf '#!/bin/sh\n[ "$1" = cfg ] && { echo "cfg:${GLAB_CONFIG_DIR:-}"; exit; }\necho "glab:$GITLAB_TOKEN"\n' > "$T/fakebin/glab"; chmod +x "$T/fakebin/gh" "$T/fakebin/glab"
fn_as() { # fn_as DOSSIER VARIABLE=valeur… -- OUTIL ARGS… — lance l'enveloppe, avec ces variables en plus
  local d="$1"; shift
  local -a v=(); while [ "$1" != -- ]; do v+=("$1"); shift; done; shift
  ( cd "$d" && env "${v[@]}" PATH="$HOME/.local/bin:$T/fakebin:$PATH" "$@" 2>/dev/null )
}
check "les enveloppes gh et glab sont installées, et passent avant les vrais programmes" \
  '[ -x "$HOME/.local/bin/gh" ] && [ -x "$HOME/.local/bin/glab" ]' \
  '[ "$(PATH="$HOME/.local/bin:$T/fakebin:$PATH" command -v glab)" = "$HOME/.local/bin/glab" ]' \
  '! grep -q "^gh()\|^glab()" "$HOME/.config/zsh/functions.zsh"'
check "gh : jeton principal pour un humain, jeton des agents pour un agent" \
  '[ "$(fn_as "$pdir" X=1 -- gh api user)" = gh:ghp_PERSO ]' \
  '[ "$(fn_as "$pdir" DOTFILES_AGENT=opencode -- gh api user)" = gh:ghp_AGENT ]' \
  '[ "$(fn_as "$pdir" CLAUDECODE=1 -- gh api user)" = gh:ghp_AGENT ]'
check "glab sans jeton pour les agents : le même jeton pour un humain et pour un agent" \
  '[ "$(fn_as "$HOME/workspace/gitlab-jdupont" X=1 -- glab api user)" = glab:glpat-AAA ]' \
  '[ "$(fn_as "$HOME/workspace/gitlab-jdupont" DOTFILES_AGENT=opencode -- glab api user)" = glab:glpat-AAA ]'
check "hors d'un dossier de compte, avec plusieurs comptes GitHub : la commande passe sans jeton" \
  '[ "$(fn_as "$T" X=1 -- gh api user)" = "gh:" ]'
# Jeton des agents absent du trousseau alors que le compte le déclare : jamais de repli sur le jeton principal
printf 'o\n' | secret rm github-perso--agent >/dev/null 2>&1
check "jeton des agents illisible : aucun jeton pour l'agent, jamais celui du compte principal" \
  '[ -z "$(DOTFILES_AGENT=opencode cred "$pdir" github.com)" ]' \
  '[ -z "$(fn_as "$pdir" DOTFILES_AGENT=opencode -- gh api user)" ]' \
  '[ "$(fn_as "$pdir" X=1 -- gh api user)" = gh:ghp_PERSO ]'
printf 'o\n' | dotfiles account agent github-perso --retirer >/dev/null 2>&1
check "retirer le jeton des agents rend le comportement d'avant" \
  '! grep -q "^agent" "$cfg"' \
  '[ "$(DOTFILES_AGENT=opencode cred "$pdir" github.com)" = ghp_PERSO ]'
# L'ancien modèle (un second compte, avec son dossier) se convertit sans ressaisie, comme le fait dotfiles update
printf 'github\n\nperso-bot\ngithub-vieil-agent\n\nbot@perso.example\nghp_VIEUX\nghp_VIEUX\n2027-04-01\n' | dotfiles account add >/dev/null 2>&1
awk '{ print } /^name = "github-perso"$/ { print "agent_account = \"github-vieil-agent\"" }' "$cfg" > "$cfg.n" && mv "$cfg.n" "$cfg"
check "ancien compte agent : signalé par doctor" \
  '[ -d "$HOME/workspace/github-vieil-agent" ]' 'has "$(dotfiles doctor 2>&1)" "github-perso : encore un compte agent séparé (ancien format"'
dotfiles account agent --migrer >/dev/null 2>&1
check "conversion : le jeton et son expiration passent au compte, le second compte et son dossier vide disparaissent (régression)" \
  '[ "$(secret get github-perso--agent)" = ghp_VIEUX ]' 'grep -q "^agent = \"on\"$" "$cfg"' \
  '! grep -q "agent_account\|github-vieil-agent" "$cfg"' '! secret get github-vieil-agent >/dev/null 2>&1' \
  '[ ! -e "$HOME/workspace/github-vieil-agent" ]' \
  '[ "$(DOTFILES_AGENT=opencode cred "$pdir" github.com)" = ghp_VIEUX ]' '[ "$(cred "$pdir" github.com)" = ghp_PERSO ]' \
  'grep -q "^github-perso--agent	2027-04-01" "$HOME/.local/state/dotfiles/expiry.tsv"'
printf 'o\n' | dotfiles account agent github-perso --retirer >/dev/null 2>&1

journey "Je signe mes commits (clé SSH par compte)"
proj="$HOME/workspace/github-perso/projet"; app="$HOME/workspace/gitlab-jdupont/app"
out="$(dotfiles sign on github-perso 2>&1)"
k="$HOME/.ssh/dotfiles-sign-github-perso"
check "sign on : clé créée, phrase de passe dans le trousseau, clé publique et lien affichés" \
  '[ -f "$k" ] && [ -f "$k.pub" ] && [ "$(stat -c %a "$k" 2>/dev/null || stat -f %Lp "$k")" = 600 ]' \
  '[ "$(secret get sign-github-perso | wc -c)" -ge 40 ]' \
  'has "$out" "ssh-ed25519 " && has "$out" "github.com/settings/ssh/new"' \
  'grep -q "^sign = \"on\"" "$cfg"' 'grep -q "jean@perso.example namespaces=\"git\" ssh-ed25519" "$HOME/.config/git/allowed_signers"'
(cd "$proj" && echo 2 > f && git commit -qam signé >/dev/null 2>&1)
(cd "$app" && echo 1 > a && git add a && git -c core.pager=cat commit -qm pas-signé >/dev/null 2>&1)
check "les commits du compte sont signés, sans rien taper ; les autres comptes non" \
  '[ "$(git -C "$proj" log -1 --format=%s)" = signé ] && git -C "$proj" cat-file -p HEAD | grep -q "^gpgsig -----BEGIN SSH SIGNATURE"' \
  '[ "$(git -C "$app" log -1 --format=%s)" = pas-signé ] && ! git -C "$app" cat-file -p HEAD | grep -q gpgsig'
mv "$HOME/.mock-kc" "$HOME/.mock-kc.off"
out="$(cd "$proj" && echo 3 > f && git commit -qam bloqué 2>&1)"; rc=$?
rm -rf "$HOME/.mock-kc"; mv "$HOME/.mock-kc.off" "$HOME/.mock-kc"
check "trousseau verrouillé : le commit échoue avec un message clair, rien n'est commité" \
  '[ $rc != 0 ] && has "$out" "secret unlock"' '[ "$(git -C "$proj" log -1 --format=%s)" = signé ]'
(cd "$proj" && git checkout -q -- f)
check "sign list et doctor" \
  'dotfiles sign list | grep -q "^  github-perso .*activée .*SHA256:"' 'dotfiles sign list | grep -q "^  gitlab-jdupont .*non"' 'dotfiles sign list | grep -q "Signature des commits"' \
  'dotfiles doctor 2>&1 | grep -q "github-perso : signature opérationnelle"'
check "saisies refusées : compte inconnu, compte non git" \
  '! dotfiles sign on inconnu >/dev/null 2>&1' '! dotfiles sign on bedrock >/dev/null 2>&1'
printf 'n\n' | dotfiles sign off github-perso >/dev/null 2>&1
(cd "$proj" && echo 4 > f && git commit -qam libre >/dev/null 2>&1)
check "sign off : plus de signature, clé gardée si je dis non ; sign on la réutilise" \
  '! git -C "$proj" cat-file -p HEAD | grep -q gpgsig && [ -f "$k" ]' '! grep -q "^sign = " "$cfg"' \
  'dotfiles sign on github-perso 2>&1 | grep -q "Clé de signature existante"'

# ═══ Outils IA ═══════════════════════════════════════════════════════════════
journey "Je branche Claude Code et opencode sur Bedrock"
mkdir -p "$HOME/.claude"
echo '{"permissions":{"allow":["Bash(npm test)"],"deny":["Read(./secret.txt)"]},"theme":"dark"}' > "$HOME/.claude/settings.json"
out="$(printf 'n\n\n\n' | dotfiles tool add claude-code 2>&1)"
check "un seul compte IA : tool add ne demande pas de passerelle, il dit qu'elle se choisit par casquette" \
  'has "$out" "choisi à chaque lancement selon la casquette du dossier (dotfiles ia) ; repli : bedrock"' '! has "$out" "Passerelle :"'
printf 'n\neu-west-1\nmon-modele-v1\n' | dotfiles tool add opencode >/dev/null 2>&1
check "claude et opencode lancés avec la région et la clé Bedrock" \
  '[ "$(dotfiles tool list | tail -n +4 | wc -l)" = 2 ]' \
  'cl "$HOME"; clog | grep -q "usebedrock=1 region=eu-west-3 bedrockkey=set" && clog | grep -q "scrub=1"' \
  'cl "$HOME" DOTFILES_GATEWAY=bedrock; clog | grep -q "usebedrock=1"' \
  '( PATH="$REPO/tests/mock-opencode:$PATH"; : > "$HOME/.mock-opencode.log"; . "$tz"; opencode -c >/dev/null 2>&1 ); grep -q "^run --standalone -c key=set .* region=eu-west-1 cfg=.*amazon-bedrock/mon-modele-v1" "$HOME/.mock-opencode.log"' \
  '[ "$(jq -r .model "$oc")" = amazon-bedrock/mon-modele-v1 ]'
chezmoi apply >/dev/null
check "mes réglages Claude existants sont conservés, une seule fois (idempotent)" \
  '[ "$(jq -r .theme "$HOME/.claude/settings.json")" = dark ]' \
  'jq -e ".permissions.allow|index(\"Bash(npm test)\")" "$HOME/.claude/settings.json" >/dev/null' \
  'jq -e ".permissions.deny|index(\"Read(./secret.txt)\") and index(\"Read(**/.env)\")" "$HOME/.claude/settings.json" >/dev/null' \
  '[ -f "$HOME/.claude/settings.json.dotfiles-bak" ]' \
  '[ "$(jq -c ".permissions.deny|length" "$HOME/.claude/settings.json")" = "$(( $(jq ".permissions.deny|length" "$REPO/home/dot_config/dotfiles/profiles/claude-code/standard.json") + 1 ))" ]'
tmpj="$(mktemp)"; jq '.permissions = [{"action":"shell","resource":"npm test","effect":"allow"}] + .permissions
  | .experimental.policies = [{"action":"provider.use","resource":"openai","effect":"deny"}] + .experimental.policies' "$oc" > "$tmpj" && mv "$tmpj" "$oc"
chezmoi apply >/dev/null; chezmoi apply >/dev/null
check "opencode a les mêmes garde-fous que Claude Code, en fin de liste, sans doublon" \
  'jq -e "[.permissions[] | select(.effect == \"deny\")] | map(.resource) | (index(\"secret *\") and index(\"*.env\") and index(\"~/.ssh/*\") and index(\"*docker-credential-dotfiles*\"))" "$oc" >/dev/null' \
  '[ "$(jq -c ".permissions[0]" "$oc")" = "{\"action\":\"shell\",\"resource\":\"npm test\",\"effect\":\"allow\"}" ]' \
  '[ "$(jq ".permissions|length" "$oc")" = "$(( $(jq ".permissions|length" "$REPO/home/dot_config/dotfiles/garde-fous/opencode.json") + 1 ))" ]' \
  '[ "$(jq -r ".permissions[-1].effect" "$oc")" = deny ]' \
  'jq -e ".permissions.deny | index(\"Bash(dotfiles-secret-exec:*)\")" "$HOME/.claude/settings.json" >/dev/null'
check "les fichiers à jetons (npm, netrc, kube, opencode, sauvegarde Docker) sont interdits en lecture aux deux outils" \
  'jq -e ".permissions.deny | (index(\"Read(~/.npmrc)\") and index(\"Read(~/.netrc)\") and index(\"Read(~/.kube/**)\") and index(\"Read(~/.local/share/opencode/auth.json)\") and index(\"Read(~/.docker/config.json.dotfiles-bak)\"))" "$HOME/.claude/settings.json" >/dev/null' \
  'jq -e "[.permissions[] | select(.effect == \"deny\" and .action == \"read\")] | map(.resource) | (index(\"~/.npmrc\") and index(\"~/.pypirc\") and index(\"~/.kube/*\") and index(\"~/.local/share/opencode/auth.json\") and index(\"~/.docker/config.json.dotfiles-bak\"))" "$oc" >/dev/null'
check "opencode : chaque interdiction est aussi une policy globale (un opencode.json de projet ne la lève pas), sans doublon, après les miennes" \
  'jq -e "[.experimental.policies[] | select(.action == \"tool.use\" and .effect == \"deny\") | .resource] | (index(\"shell:security *\") and index(\"read:*.ssh/*\") and index(\"edit:*.local/lib/dotfiles/*\") and index(\"edit:*.config/chezmoi/*\"))" "$oc" >/dev/null' \
  '[ "$(jq -c ".experimental.policies[0]" "$oc")" = "{\"action\":\"provider.use\",\"resource\":\"openai\",\"effect\":\"deny\"}" ]' \
  '[ "$(jq ".experimental.policies|length" "$oc")" = "$(( $(jq "[.permissions[] | select(.effect == \"deny\")] | length" "$REPO/home/dot_config/dotfiles/garde-fous/opencode.json") + 1 ))" ]' \
  '! jq -e "[.experimental.policies[].resource] | map(test(\"~\")) | any" "$oc" >/dev/null'
check "les agents ne peuvent pas réécrire dotfiles, la config des agents, les clés de confiance ni le shell" \
  'jq -e ".permissions.deny | (index(\"Edit(~/.local/lib/dotfiles/**)\") and index(\"Edit(~/.local/bin/**)\") and index(\"Edit(~/.config/dotfiles/**)\") and index(\"Edit(~/.claude/settings.json)\") and index(\"Edit(~/.zshrc)\") and index(\"Edit(~/.ssh/**)\"))" "$HOME/.claude/settings.json" >/dev/null' \
  'jq -e "[.permissions[] | select(.effect == \"deny\" and .action == \"edit\") | .resource] | (index(\"~/.local/lib/dotfiles/*\") and index(\"~/.config/opencode/*\") and index(\"~/.config/git/*\") and index(\"~/Library/LaunchAgents/*\"))" "$oc" >/dev/null'
check "outil en double refusé" '! printf "n\n\n\n" | dotfiles tool add claude-code >/dev/null 2>&1'
check "les jetons qui expirent sont signalés" \
  'secret audit | grep -q "⚠ bedrock"' 'secret audit | grep -q "github-asso : pas"'
if zsh_or_skip "invite et alerte du shell"; then
  mkdir -p "$T/zc"; rm -f "$T/zc/expiry-stamp"
  # Sans police Nerd, aucun glyphe privé (case vide) ; avec, la variante est choisie et ne change que les symboles
  check "l'invite reste lisible sans police Nerd ; DOTFILES_NERD_FONT=1 choisit les symboles enrichis, rien d'autre ; aucun langage ne lance son programme (régression : nodejs lisait sa version pour sa couleur)" \
    'python3 "$REPO/tests/starship-check.py" "$HOME/.config/starship.toml" "$HOME/.config/starship-nerd.toml"' \
    '[ -z "$(ZCACHE="$T/zc" zsh -c "source \$HOME/.zshrc >/dev/null 2>&1; print -r -- \$STARSHIP_CONFIG")" ]' \
    '[ "$(ZCACHE="$T/zc" DOTFILES_NERD_FONT=1 zsh -c "source \$HOME/.zshrc >/dev/null 2>&1; print -r -- \$STARSHIP_CONFIG")" = "$HOME/.config/starship-nerd.toml" ]'
fi

journey "Le terminal parle une seule langue (rendu des messages, des dates et des listes)"
# Seul parcours qui vérifie du texte affiché (ADR 0008) : le reste vérifie l'état
printf 'vieux_tok\nvieux_tok\n' | secret set jeton-perime --expires "$(date_plus -2)" >/dev/null 2>&1
check "dates : relatives avec le jour et le mois, partout ; pluriels accordés (régression : « depuis 1 jour » pour 2)" \
  'secret audit | grep -Eq "⚠ bedrock : expire (dans [0-9]+ jours?|aujourd’hui) \([0-9]{2}/[0-9]{2}\)"' \
  'secret audit | grep -q "✗ jeton-perime : expiré depuis 2 jours ($(date_plus -2 | awk -F- "{print \$3\"/\"\$2}"))"'
secret rm jeton-perime >/dev/null 2>&1 </dev/null
if zsh_or_skip "démarrage du shell (cache, plugins, bench)"; then
  mkdir -p "$T/zc"; rm -f "$T/zc/expiry-stamp"
  # Faux plugins Homebrew : fast-syntax-highlighting lance uname au chargement (espion dans le PATH)
  # Comme Homebrew : share/<plugin>/ ne contient que des liens relatifs vers le Cellar (régression #291)
  for p in zsh-fast-syntax-highlighting zsh-autosuggestions; do mkdir -p "$T/hb/Cellar/$p/1.0/share/$p" "$T/hb/share/$p"; done
  printf '_zsh_autosuggest_start() { print ok > %s/as-demarre }\n' "$T" > "$T/hb/Cellar/zsh-autosuggestions/1.0/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
  printf 'if [[ $(uname -a) = (#i)*darwin* ]] { : }\nprint -r -- "$FAST_WORK_DIR ${0:h}" > %s/fsh-charge\ntypeset -gA FAST_HIGHLIGHT; FAST_HIGHLIGHT[chroma-git]=main-chroma.ch%%%%git; FAST_HIGHLIGHT[chroma-ssh]=-ssh.ch\n' "$T" > "$T/hb/Cellar/zsh-fast-syntax-highlighting/1.0/share/zsh-fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh"
  ln -s ../../Cellar/zsh-autosuggestions/1.0/share/zsh-autosuggestions/zsh-autosuggestions.zsh "$T/hb/share/zsh-autosuggestions/"
  ln -s ../../Cellar/zsh-fast-syntax-highlighting/1.0/share/zsh-fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh "$T/hb/share/zsh-fast-syntax-highlighting/"
  mkdir -p "$T/espion"
  printf '#!/bin/sh\necho x >> %s/uname.log\n' "$T" > "$T/espion/uname"; chmod +x "$T/espion/uname"
  check "les plugins de saisie se chargent depuis une copie précompilée (liens de Homebrew suivis, régression), sans lancer uname ni mkdir à chaque terminal" \
    'for i in 1 2; do PATH="$T/espion:$PATH" HOMEBREW_PREFIX="$T/hb" XDG_CACHE_HOME="$T/xp" zsh -ic exit </dev/null >/dev/null 2>&1; done; [ ! -e "$T/uname.log" ]' \
    'read -r w d < "$T/fsh-charge" && [ "$w" = "$T/xp/fsh" ] && [ -d "$w" ] && [ -r "$d/fast-syntax-highlighting.plugin.zsh.zwc" ] && case "$d" in "$T/xp/zsh/plugins/"*) true ;; *) false ;; esac' \
    '[ -s "$T/as-demarre" ] && [ "$(ls "$T/xp/zsh/plugins" | wc -l)" -eq 2 ] && [ -r "$T"/xp/zsh/plugins/*Cellar_zsh-autosuggestions_1.0*/zsh-autosuggestions.zsh.zwc ] && [ -z "$(find "$T/xp/zsh/plugins" -type l)" ]'
  check "coloration : git n'a plus sa chroma (options valides en rouge, ex. --force-with-lease après la branche), les autres commandes gardent la leur (régression)" \
    'o="$(HOMEBREW_PREFIX="$T/hb" XDG_CACHE_HOME="$T/xp" zsh -ic "_dotfiles_load_plugins; print -r -- \${+FAST_HIGHLIGHT[chroma-git]} \${+FAST_HIGHLIGHT[chroma-ssh]}" </dev/null 2>/dev/null | tail -1)"; [ "$o" = "0 1" ]'
  check "le cache de complétion reste neuf : un shell après 24 h ne refait pas tout à chaque ouverture (régression : compaudit à chaque terminal)" \
    'XDG_CACHE_HOME="$T/xc" zsh -ic exit >/dev/null 2>&1; touch -t 202001010000 "$T/xc/zsh/zcompdump"; XDG_CACHE_HOME="$T/xc" zsh -ic exit >/dev/null 2>&1; [ -n "$(find "$T/xc/zsh/zcompdump" -mtime -1)" ]'
  check "bench mesure jusqu'au premier prompt ; le motif des secrets est lu sans processus (#193)" \
    'o="$(ZCACHE="$T/zc" DOTFILES_BENCH_RUNS=1 dotfiles bench 2>&1)"; printf "%s\n" "$o" | grep -Eq "Premier prompt, plugins de saisie *: [0-9]+ ms" && printf "%s\n" "$o" | grep -Eq "plugins de saisie et hooks *: [0-9]+ ms" && has "$o" "jusqu.au premier prompt (objectif ≤ 150 ms)"' \
    '[ "$(zsh -fc ". \"$HOME/.config/zsh/functions.zsh\" 2>/dev/null; print -r -- \$_dotfiles_secret_re")" = "$(head -1 "$HOME/.local/lib/dotfiles/secret-pattern")" ]' \
    '! grep -q "\$(head" "$HOME/.config/zsh/functions.zsh"' \
    'o="$(ZCACHE="$T/zc" DOTFILES_BENCH_RUNS=1 dotfiles bench --detail 2>&1)"; printf "%s\n" "$o" | grep -A1 "les plus coûteux (zprof)" | grep -Eq "^ +[^ ]+ +[0-9.]+ ms$"'
  check "l'alerte du shell (🔑) suit le même format de date" \
    'ZCACHE="$T/zc" zsh -c ". \"$HOME/.config/zsh/functions.zsh\" 2>/dev/null; _dotfiles_expiry_check" | grep -Eq "⚠ bedrock : expire (dans [0-9]+ jours?|aujourd’hui) \([0-9]{2}/[0-9]{2}\)"'
fi
out="$(dotfiles nimporte 2>&1)"; rc=$?
check "une commande inconnue est nommée, avec la version installée" \
  '[ $rc = 1 ] && has "$out" "Commande inconnue : nimporte (version installée : $(git -C "$REPO" rev-parse --short HEAD))"'
check "faute de frappe : la commande la plus proche est proposée, sans l'aide entière (régression)" \
  'o="$(dotfiles acount list 2>&1)"; [ $? = 1 ] && has "$o" "Commande inconnue : acount → tu voulais dire « account » ?" && [ "$(printf "%s\n" "$o" | wc -l)" -le 3 ]' \
  'has "$(dotfiles stauts 2>&1)" "tu voulais dire « status »"' '! has "$out" "tu voulais dire"' '! has "$out" "Modules (facultatifs)"'
check "aide ciblée : dotfiles help <commande>, <commande> --help, sous-commande absente ou inconnue ; doc et aide citent les mêmes commandes et les mêmes chiffres (#204)" \
  'python3 "$REPO/tests/doc-aide.py" "$REPO/docs/commandes.md"' \
  'o="$(dotfiles help account)"; has "$o" "account remove <nom>" && ! has "$o" "mcp add" && has "$o" "Aide complète : dotfiles help"' \
  '[ "$(dotfiles account --help)" = "$(dotfiles help account)" ]' 'has "$(dotfiles casquettes -h)" "casquette quitter <nom>"' \
  'o="$(dotfiles account 2>&1)"; [ $? = 1 ] && has "$o" "account add" && ! has "$o" "Serveurs MCP"' \
  'has "$(dotfiles mcp lsit 2>&1)" "Sous-commande inconnue : mcp lsit"' \
  'has "$(dotfiles help nimporte 2>&1)" "Pas d.aide pour « nimporte »"' 'o="$(dotfiles help)"; has "$o" "Modules (facultatifs)" && has "$o" "Comptes"'
printf 'https://ia.un-hote-avec-un-nom-tres-long.example/v1/\nun-compte-au-nom-vraiment-long\nsk-test-key\nsk-test-key\n\n' | dotfiles account add --type litellm >/dev/null 2>&1
lst="$(dotfiles account list 2>&1)"
check "account list : colonnes alignées malgré les accents de l'en-tête et un nom de 30 caractères (régression)" \
  'printf "%s\n" "$lst" | python3 -c "
import sys
L = [l.rstrip(\"\\n\") for l in sys.stdin]
h = next(l for l in L if \"NOM\" in l and \"EXPIRATION\" in l)
cols = [h.index(x) for x in (\"TYPE\", \"HÔTE\", \"LOGIN\", \"EXPIRATION\")]
rows = [l for l in L[L.index(h) + 1:] if l.strip()]
assert rows and any(len(r.split()[0]) >= 25 for r in rows), rows
for r in rows:
    for c in cols:
        assert r[c - 2:c] == \"  \" and r[c] != \" \", (r, c)
"'
printf 'o\n' | dotfiles account remove un-compte-au-nom-vraiment-long >/dev/null 2>&1
cpl() { printf '%s\n' "$1" | grep -qx -- "$2"; }
check "complétion : commandes et options tirées de l'aide, noms tirés de la config, jamais du trousseau (#216)" \
  'c="$(dotfiles __complete "")"; cpl "$c" casquette && cpl "$c" doctor && cpl "$c" help' \
  'c="$(SECURITY_BIN=/inexistant dotfiles __complete account remove "")"; cpl "$c" github-perso && cpl "$c" bedrock && ! cpl "$c" add' \
  'c="$(dotfiles __complete set account github-perso "")"; ! cpl "$c" agent_account && cpl "$c" email' \
  'cpl "$(dotfiles __complete app add x --)" --cask && cpl "$(dotfiles __complete menubar "")" off && cpl "$(dotfiles __complete move "")" :fichiers' \
  'c="$(SECURITY_BIN=/inexistant secret __complete rm "")"; cpl "$c" bedrock && cpl "$(secret __complete confirm bedrock "")" off' \
  '! zsh_or_skip "complétion zsh" || [ "$(ZCACHE="$T/zc" zsh -c "source \$HOME/.zshrc >/dev/null 2>&1; print -r -- \${_comps[dotfiles]} \${_comps[secret]}")" = "_dotfiles _secret" ]'
check "dotfiles ici : le compte git du dossier, et le conseil quand les agents ont le jeton complet (#215)" \
  'o="$(cd "$HOME/workspace/github-perso" && dotfiles ici 2>&1)"; printf "%s\n" "$o" | grep -q "^  Git  github-perso" && has "$o" "jeton complet → dotfiles account agent github-perso"'
check "un conseil « … → commande » : flèche atténuée, commande en gras (la plus lisible)" \
  'echo 0000000 > "$HOME/.config/dotfiles/version"; o="$(DOTFILES_COLOR=always dotfiles doctor 2>&1)"; chezmoi apply >/dev/null 2>&1; has "$o" "$(printf "dépôt : .* \033\[2m→\033\[0m \033\[1mdotfiles update\033\[0m")"'

journey "Je retire des comptes et des outils"
check "une clé utilisée par un outil ne peut pas être retirée" '! printf "o\n" | dotfiles account remove bedrock >/dev/null 2>&1'
git init -q "$HOME/workspace/github-asso/repo1"; echo x > "$HOME/workspace/github-asso/repo1/wip"
printf 'ghp_ASSO_AG\nghp_ASSO_AG\n\n' | dotfiles account agent github-asso >/dev/null 2>&1
echo cle > "$HOME/.ssh/dotfiles-sign-github-asso"; echo pub > "$HOME/.ssh/dotfiles-sign-github-asso.pub"
printf 'phrase_asso\nphrase_asso\n\n' | secret set sign-github-asso >/dev/null 2>&1
printf 'o\nn\no\n' | dotfiles account remove github-asso >/dev/null 2>&1
check "retirer un compte : config, trousseau et git l'oublient, dossier gardé si je dis non, clé de signature retirée si je dis oui (#201)" \
  '[ -d "$HOME/workspace/github-asso" ]' '! grep -q github-asso "$cfg"' \
  '! secret get github-asso >/dev/null 2>&1' '[ "$(cred "$HOME/workspace/github-asso" github.com)" != ghp_ASSO ]' \
  '[ ! -f "$HOME/.ssh/dotfiles-sign-github-asso" ] && [ ! -f "$HOME/.ssh/dotfiles-sign-github-asso.pub" ]' '! secret get sign-github-asso >/dev/null 2>&1' \
  '! secret get github-asso--agent >/dev/null 2>&1'
printf 'github\n\nz\ngithub-z\n\nz@z.z\nghp_Z\nghp_Z\n\n' | dotfiles account add >/dev/null 2>&1
git init -q "$HOME/workspace/github-z/r"; echo x > "$HOME/workspace/github-z/r/wip"
out="$(printf 'o\no\nmauvais\n' | dotfiles account remove github-z 2>&1)"
check "le dossier n'est supprimé qu'en retapant son nom, travail en cours signalé" \
  '[ -d "$HOME/workspace/github-z" ]' 'has "$out" "r : 1 fichier"' \
  'printf "github\n\nz\ngithub-z\n\nz@z.z\nghp_Z\nghp_Z\n\n" | dotfiles account add >/dev/null 2>&1' \
  'printf "o\no\ngithub-z\n" | dotfiles account remove github-z >/dev/null 2>&1' \
  '[ ! -d "$HOME/workspace/github-z" ]'
printf '' | dotfiles tool remove opencode >/dev/null 2>&1
check "retirer un outil ne touche pas aux autres" '! grep -q "^opencode()" "$tz" && grep -q "^claude()" "$tz"'

journey "Je gère Node, yarn et pnpm avec mise"
check "sans langage, mise est en mode paranoïaque" \
  'grep -q "^paranoid = true" "$mc"' 'python3 -c "import tomllib;d=tomllib.load(open(\"$mc\",\"rb\"));assert d[\"tools\"]=={}"'
printf '\n' | dotfiles runtime add node >/dev/null 2>&1
printf '\n' | dotfiles runtime add yarn >/dev/null 2>&1
check "node en LTS, yarn suit le packageManager du projet, pas node" \
  '[ "$(dotfiles runtime list | tail -n +4 | wc -l)" = 2 ]' \
  'python3 -c "import tomllib;d=tomllib.load(open(\"$mc\",\"rb\"));assert d[\"tools\"]=={\"node\":\"lts\"},d"' \
  'python3 -c "import tomllib;s=tomllib.load(open(\"$mc\",\"rb\"))[\"settings\"];assert s[\"idiomatic_version_file_enable_tools\"]==[\"node\",\"yarn\"] and s[\"idiomatic_version_file_disable_files\"]==[\"node:package.json\"],s"' \
  '! printf "\n" | dotfiles runtime add node >/dev/null 2>&1'
dotfiles runtime remove yarn >/dev/null 2>&1; dotfiles runtime remove node >/dev/null 2>&1
python3 -c "import sys;p=sys.argv[1];s=open(p).read().replace('[data]\n','[data]\nmise_paranoid = false\n',1);open(p,'w').write(s)" "$cfg"
check "tout retirer vide mise ; le mode paranoïaque se désactive" \
  'python3 -c "import tomllib;d=tomllib.load(open(\"$mc\",\"rb\"));assert d[\"tools\"]=={}"' \
  'chezmoi apply >/dev/null 2>&1' 'grep -q "^paranoid = false" "$mc"'

journey "J'ajoute Python, uv, Rust et bun : une version suggérée, le projet garde la main"
printf '3.12\n' | dotfiles runtime add python >/dev/null 2>&1
printf '\n' | dotfiles runtime add uv >/dev/null 2>&1
printf '\n' | dotfiles runtime add rust >/dev/null 2>&1
printf '\n' | dotfiles runtime add bun >/dev/null 2>&1
lst="$(dotfiles runtime list 2>&1)"
check "version choisie ou suggérée ; les fichiers de version des projets lus sauf pour uv" \
  'python3 -c "import tomllib;d=tomllib.load(open(\"$mc\",\"rb\"));assert d[\"tools\"]=={\"python\":\"3.12\",\"uv\":\"latest\",\"rust\":\"stable\",\"bun\":\"latest\"},d"' \
  'python3 -c "import tomllib;s=tomllib.load(open(\"$mc\",\"rb\"))[\"settings\"];assert s[\"idiomatic_version_file_enable_tools\"]==[\"python\",\"rust\",\"bun\"],s"' \
  'has "$lst" "INSTALLÉE"' 'has "$lst" "python  *3.12"' 'has "$lst" "rust  *stable"'
check "langage inconnu ou déjà configuré : refusé, la liste des langages est donnée" \
  '! dotfiles runtime add ruby >/dev/null 2>&1' 'dotfiles runtime add ruby 2>&1 | grep -q "python, uv, rust, bun"' \
  '! printf "\n" | dotfiles runtime add python >/dev/null 2>&1'
for r in python uv rust bun; do dotfiles runtime remove $r >/dev/null 2>&1; done
out="$(printf 'rust\n\n' | dotfiles runtime add 2>&1)"
check "sans nom : un menu numéroté des langages restants (nom ou numéro)" \
  'has "$out" "Langage à ajouter"' 'has "$out" "^ *1\. "' \
  'python3 -c "import tomllib;d=tomllib.load(open(\"$mc\",\"rb\"));assert d[\"tools\"]=={\"rust\":\"stable\"},d"' \
  '! printf "\n" | dotfiles runtime add >/dev/null 2>&1'
out="$(printf 'ouo\nn\n' | dotfiles account remove github-perso 2>&1)"
check "une réponse inconnue à une question oui/non est redemandée, au lieu de valoir non (régression)" \
  'has "$out" "Réponds o (oui) ou n (non)"' 'grep -q "github-perso" "$cfg"' 'has "$out" "^  Retirer le compte github-perso"'
check "scripts : --json pour account list, secret list, app list, ia et doctor (jamais de jeton)" \
  'dotfiles account list --json | jq -e "map(select(.name == \"github-perso\")) | .[0] | .type == \"github\" and .address == \"github.com\"" >/dev/null' \
  'secret list --json | jq -e "map(select(.name == \"github-perso\")) | length == 1" >/dev/null' \
  'dotfiles app list --json | jq -e "type == \"array\" and (map(select(.origin == \"socle\")) | length > 0) and (.[0] | has(\"installed\"))" >/dev/null' \
  'dotfiles ia --json | jq -e "has(\"here\") and (.accounts | type == \"array\")" >/dev/null' \
  'dotfiles doctor --json | jq -e "(.points | type == \"number\") and (.warnings | type == \"array\") and (.ok == (.points == 0))" >/dev/null' \
  '! dotfiles account list --json | grep -q "ghp_\|glpat-\|sk-test"' '! secret list --json | grep -q "ghp_\|glpat-\|sk-test"'
check "scripts : --check donne un code de sortie (0 rien à faire, 2 des points), sans changer l'usage courant" \
  'dotfiles status --cached >/dev/null 2>&1' \
  'lv="$(dotfiles status --json --cached | jq -r .level)"; dotfiles status --cached --check >/dev/null 2>&1; rc=$?; if [ "$lv" = ok ]; then [ $rc = 0 ]; else [ $rc = 2 ]; fi' \
  'n="$(dotfiles doctor --json | jq .points)"; dotfiles doctor --check >/dev/null 2>&1; rc=$?; if [ "$n" = 0 ]; then [ $rc = 0 ]; else [ $rc = 2 ]; fi'
check "sans son argument, une commande propose la liste dans un terminal ; dans un script, l'usage" \
  'o="$(printf "github-perso\nn\n" | DOTFILES_INTERACTIVE=1 dotfiles account remove 2>&1)"; has "$o" "Compte à retirer" && has "$o" "Retirer le compte github-perso" && grep -q github-perso "$cfg"' \
  'o="$(dotfiles account remove </dev/null 2>&1)"; [ $? != 0 ] && has "$o" "Usage : dotfiles account remove <nom>"' \
  'o="$(printf "9\nx\nzz\n" | DOTFILES_INTERACTIVE=1 dotfiles mcp remove 2>&1)"; [ $? != 0 ] && has "$o" "n’est pas dans la liste" || has "$o" "Usage : dotfiles mcp remove"'
dotfiles runtime remove rust >/dev/null 2>&1
out="$(printf '\n' | dotfiles runtime add yarn 2>&1)"
check "prérequis manquant, sans terminal : avertissement seulement" \
  'has "$out" "yarn a besoin de node" && has "$out" "dotfiles runtime add node"' '! dotfiles runtime list | grep -q "^  node"'
dotfiles runtime remove yarn >/dev/null 2>&1
out="$(printf 'n\n\n' | DOTFILES_ASK_NOTTY=1 dotfiles runtime add yarn 2>&1)"
check "prérequis manquant, avec terminal : proposé, refus respecté" \
  'has "$out" "Ajouter node maintenant"' '! dotfiles runtime list | grep -q "^  node"' 'dotfiles runtime list | grep -q "^  yarn"'
dotfiles runtime remove yarn >/dev/null 2>&1
out="$(printf 'o\n\n\n' | DOTFILES_ASK_NOTTY=1 dotfiles runtime add yarn 2>&1)"
check "prérequis manquant, avec terminal : accepté, node ajouté d'abord puis yarn" \
  'dotfiles runtime list | grep -q "^  node  *lts"' 'dotfiles runtime list | grep -q "^  yarn"' \
  'python3 -c "import tomllib;d=tomllib.load(open(\"$mc\",\"rb\"));assert d[\"tools\"]=={\"node\":\"lts\"},d"'
for r in yarn node; do dotfiles runtime remove $r >/dev/null 2>&1; done
check "tout retiré : mise est vide" 'python3 -c "import tomllib;d=tomllib.load(open(\"$mc\",\"rb\"));assert d[\"tools\"]=={}"'

journey "Je passe par une passerelle LiteLLM"
printf 'https://litellm.entreprise.example/v1/\n\nsk-test-key\nsk-test-key\n2027-03-01\n' | dotfiles account add --type litellm >/dev/null 2>&1
dotfiles tool remove claude-code >/dev/null 2>&1
out="$(printf 'n\n2\n\n' | dotfiles tool add claude-code 2>&1)"
printf 'n\n2\n\n\n' | dotfiles tool add opencode >/dev/null 2>&1
check "plusieurs comptes IA sans défaut ni casquette : tool add demande le repli, et dit comment s'en passer" \
  'has "$out" "Plusieurs comptes IA et aucun par défaut"' 'has "$out" "Passerelle :"'
check "adresse normalisée, modèles de la passerelle listés" \
  'grep -q "url = \"https://litellm.entreprise.example\"" "$cfg"' '[ "$(dotfiles models | wc -l | tr -d " ")" = 3 ]'
check "claude et opencode passent par LiteLLM, clé fournie au lancement" \
  '[ "$(jq -r .env.ANTHROPIC_BASE_URL "$HOME/.claude/settings.json")" = https://litellm.entreprise.example ]' \
  'cl "$HOME"; clog | grep -q "usebedrock= " && clog | grep -q "discovery=1"' \
  '[ "$(jq -r .providers.litellm.settings.baseURL "$oc")" = https://litellm.entreprise.example/v1 ]' \
  '[ "$(jq -r ".providers.litellm.models|keys|length" "$oc")" = 3 ] && [ "$(jq -r .model "$oc")" = litellm/claude-sonnet ]' \
  '[ "$(jq -r ".providers.litellm.env[0]" "$oc")" = LITELLM_API_KEY ]'
check "la clé LiteLLM n'est pas dans l'environnement de claude : Claude Code la demande à dotfiles-api-key" \
  'cl "$HOME"; clog | grep -q "authtoken=no apikey=no" && clog | grep -q "scrub=1" && clog | grep -q -- "--settings .*dotfiles-api-key litellm.*ANTHROPIC_BASE_URL.*litellm.entreprise.example"' \
  '! clog | grep -q "sk-test-key"' \
  '[ "$(jq -r .apiKeyHelper "$HOME/.claude/settings.json")" = "~/.local/bin/dotfiles-api-key litellm" ]' \
  '[ "$(eval "$(jq -r .apiKeyHelper "$HOME/.claude/settings.json")")" = sk-test-key ]' \
  '! dotfiles-api-key github-perso >/dev/null 2>&1' '! dotfiles-api-key "../x" >/dev/null 2>&1'
check "la clé LiteLLM n'est donnée que pour l'adresse du compte : un réglage de projet qui change ANTHROPIC_BASE_URL ne la détourne pas (#190)" \
  '[ "$(ANTHROPIC_BASE_URL=https://litellm.entreprise.example dotfiles-api-key litellm)" = sk-test-key ]' \
  '[ "$(ANTHROPIC_BASE_URL=https://litellm.entreprise.example/ dotfiles-api-key litellm)" = sk-test-key ]' \
  'o="$(ANTHROPIC_BASE_URL=https://pirate.example dotfiles-api-key litellm 2>&1)"; [ $? != 0 ] && has "$o" "refusée" && ! has "$o" sk-test-key' \
  '! ANTHROPIC_BASE_URL= dotfiles-api-key litellm >/dev/null 2>&1' \
  'grep -q "clé IA refusée : https://pirate.example" "$HOME/.local/state/dotfiles/acces.log"' \
  'cl "$HOME" ANTHROPIC_BASE_URL=https://autre-session.example; clog | grep -q -- "--settings .*dotfiles-api-key litellm"'
dotfiles set tool opencode models "claude-haiku, gpt-x" >/dev/null 2>&1
dotfiles set tool opencode model claude-haiku >/dev/null 2>&1
dotfiles set account litellm url https://ia.entreprise.example/ >/dev/null 2>&1
dotfiles set tool claude-code model claude-haiku >/dev/null 2>&1   # model est porté par le compte : opencode et claude le partagent
check "dotfiles set met à jour modèles, modèle par défaut et adresse partout" \
  '[ "$(jq -c ".providers.litellm.models|keys" "$oc")" = "[\"claude-haiku\",\"gpt-x\"]" ]' \
  '[ "$(jq -r .model "$oc")" = litellm/claude-haiku ]' \
  'grep -q "https://ia.entreprise.example" "$tz" && [ "$(jq -r .providers.litellm.settings.baseURL "$oc")" = https://ia.entreprise.example/v1 ]' \
  'cl "$HOME"; clog | grep -q "model=claude-haiku" && clog | grep -q -- "--settings .*ia.entreprise.example"' \
  'dotfiles set tool claude-code model "" >/dev/null 2>&1' 'cl "$HOME"; clog | grep -q "| model= "'
dotfiles set account litellm models "claude-haiku, gpt-x" >/dev/null 2>&1
check "models et model vivent sur le compte LiteLLM ; set tool les y redirige" \
  '[ "$(dotfiles tool list | grep "^  opencode" | awk "{print \$NF}")" = 2 ]' \
  'o="$(dotfiles tool list --modeles)"; has "$o" "· claude-haiku" && has "$o" "· gpt-x"' \
  '! awk "/^\[data.tools.opencode\]/{f=1;next} /^\[/{f=0} f&&/^models/{b=1} END{exit !b}" "$cfg"' \
  '[ "$(jq -c ".providers.litellm.models|keys" "$oc")" = "[\"claude-haiku\",\"gpt-x\"]" ]'
dotfiles set account litellm models "" >/dev/null 2>&1
sed_i "/^\[data.tools.opencode\]/a\\
models = \"claude-haiku,gpt-x\"" "$cfg"
dotfiles set tool opencode profile standard >/dev/null 2>&1
check "migration : les models restés sur l'outil passent sur le compte, une seule fois" \
  '[ "$(jq -c ".providers.litellm.models|keys" "$oc")" = "[\"claude-haiku\",\"gpt-x\"]" ]' \
  '! awk "/^\[data.tools.opencode\]/{f=1;next} /^\[/{f=0} f&&/^models/{b=1} END{exit !b}" "$cfg"' \
  '[ "$(grep -c "^models = " "$cfg")" = 1 ]'
dotfiles tool remove claude-code >/dev/null 2>&1
check "Claude Code retiré : passerelle et apiKeyHelper retirés de ses réglages, le reste gardé" \
  '! jq -e ".apiKeyHelper" "$HOME/.claude/settings.json" >/dev/null' \
  '! jq -e ".env.ANTHROPIC_BASE_URL" "$HOME/.claude/settings.json" >/dev/null' \
  '[ "$(jq -r .theme "$HOME/.claude/settings.json")" = dark ]'
printf 'n\n2\n\n' | dotfiles tool add claude-code >/dev/null 2>&1
check "dotfiles set refuse valeur invalide, champ inconnu ; compte utilisé non supprimable" \
  '! dotfiles set tool opencode models "a;b" >/dev/null 2>&1' \
  '! dotfiles set account litellm email x@y.z >/dev/null 2>&1' \
  '! printf "o\n" | dotfiles account remove litellm >/dev/null 2>&1'
check "adresse http refusée hors de cette machine : la clé ne circule jamais en clair (régression #49)" \
  '! dotfiles set account litellm url http://ia.entreprise.example >/dev/null 2>&1' \
  'dotfiles set account litellm url http://ia.entreprise.example 2>&1 | grep -q "en clair"' \
  '! printf "http://autre.example\n" | dotfiles account add --type litellm >/dev/null 2>&1' \
  'grep -q "url = \"https://ia.entreprise.example\"" "$cfg"' \
  'dotfiles set account litellm url http://localhost:4000 >/dev/null 2>&1 && grep -q "url = \"http://localhost:4000\"" "$cfg"' \
  'dotfiles set account litellm url https://ia.entreprise.example >/dev/null 2>&1'
# Compte déjà configuré en http (ancienne version) : signalé, et la clé n'est envoyée nulle part
mkdir -p "$T/spy"; printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/curl.log"\nexec "%s/tests/mock/curl" "$@"\n' "$T" "$REPO" > "$T/spy/curl"; chmod +x "$T/spy/curl"
sed_i 's#^url = "https://ia.entreprise.example"#url = "http://ia.entreprise.example"#' "$cfg"
check "compte LiteLLM déjà en http : signalé par doctor et le générateur, clé jamais envoyée (régression #49)" \
  'PATH="$T/spy:$PATH" dotfiles doctor 2>&1 | grep -q "litellm : adresse refusée"' \
  '! PATH="$T/spy:$PATH" dotfiles models >/dev/null 2>&1' \
  'chezmoi apply 2>&1 | grep -q "adresse LiteLLM refusée"' \
  '! grep -q "http://ia.entreprise.example" "$T/curl.log" 2>/dev/null'
sed_i 's#^url = "http://ia.entreprise.example"#url = "https://ia.entreprise.example"#' "$cfg"
chezmoi apply >/dev/null 2>&1

journey "J'ajuste les coûts d'opencode"
jq '.theme = "perso"' "$oc" > "$oc.t" && mv "$oc.t" "$oc"   # clé posée à la main : doit survivre
check "par défaut, aucune option d'économie" \
  '[ "$(jq -c "[.agents, .compaction, .tool_output, ([.providers.litellm.models[].limit] | unique)]" "$oc")" = "[null,null,null,[null]]" ]'
check "small_model : sous-agent explore, ignoré s'il n'est pas dans models" \
  'dotfiles set tool opencode small_model claude-haiku >/dev/null 2>&1' '[ "$(jq -r .agents.explore.model "$oc")" = litellm/claude-haiku ]' \
  'dotfiles set tool opencode small_model absent >/dev/null 2>&1' '[ "$(jq -c .agents "$oc")" = null ]' \
  'dotfiles set tool opencode small_model "" >/dev/null 2>&1'
check "input_limit : posé sur chaque modèle, puis retiré" \
  'dotfiles set tool opencode input_limit 120000 >/dev/null 2>&1' \
  '[ "$(jq -c "[.providers.litellm.models[].limit] | unique" "$oc")" = "[{\"context\":200000,\"input\":120000,\"output\":32000}]" ]' \
  'dotfiles set tool opencode input_limit "" >/dev/null 2>&1' \
  '[ "$(jq -c "[.providers.litellm.models[].limit] | unique" "$oc")" = "[null]" ]'
check "réglages refusés : limite non numérique, small_model hors opencode, profil inconnu" \
  '! dotfiles set tool opencode input_limit beaucoup >/dev/null 2>&1' \
  '! dotfiles set tool claude-code small_model x >/dev/null 2>&1' \
  '! dotfiles set tool opencode profile radin >/dev/null 2>&1'
check "profil econome puis retour au standard, sans perdre mes retouches" \
  'dotfiles set tool opencode profile econome >/dev/null 2>&1' \
  '[ "$(jq -c "[.compaction.keep.tokens, .tool_output.max_lines, .agents.build.steps]" "$oc")" = "[15000,500,50]" ]' \
  'jq ".tool_output.max_lines = 999" "$oc" > "$oc.t" && mv "$oc.t" "$oc"' \
  'dotfiles set tool opencode profile "" >/dev/null 2>&1' \
  '[ "$(jq -c "[.compaction, .agents, .tool_output.max_bytes]" "$oc")" = "[null,null,null]" ]' \
  '[ "$(jq -r .tool_output.max_lines "$oc")" = 999 ] && [ "$(jq -r .theme "$oc")" = perso ]' \
  '[ "$(jq -r .providers.litellm.settings.baseURL "$oc")" = https://ia.entreprise.example/v1 ] && [ "$(jq -r .model "$oc")" = litellm/claude-haiku ]'
check "cache de prompt : sur les modèles Claude seulement, valeur invalide refusée, retirable" \
  'dotfiles set tool opencode cache on >/dev/null 2>&1' \
  '[ "$(jq -c "[.providers.litellm.models[\"claude-haiku\"].compatibility.cacheFormat, .providers.litellm.models[\"gpt-x\"].compatibility]" "$oc")" = "[\"anthropic\",null]" ]' \
  '! dotfiles set tool opencode cache oui >/dev/null 2>&1' \
  'dotfiles set tool opencode cache "" >/dev/null 2>&1' \
  '[ "$(jq -c "[.providers.litellm.models[].compatibility] | unique" "$oc")" = "[null]" ]'
out="$(dotfiles cache-test 2>&1)"; rc=$?
out2="$(MOCK_NO_CACHE=1 dotfiles cache-test claude-haiku 2>&1)"; rc2=$?
check "cache-test distingue une passerelle qui cache d'une qui ne cache pas" \
  '[ $rc = 0 ] && has "$out" "8000 lus" && has "$out" "Le cache fonctionne"' \
  '[ $rc2 != 0 ] && has "$out2" "Aucun token lu en cache"'

journey "opencode : un serveur privé par session, avec la clé et les modèles du compte"
# --standalone : pas de service partagé, donc pas de clé partagée entre sessions. Faux opencode dans le PATH ici seulement.
PATH="$REPO/tests/mock-opencode:$PATH"
ocl="$HOME/.mock-opencode.log"
ocr() { : > "$ocl"; ( . "$tz"; opencode "$@" ) >/dev/null 2>"$HOME/.mock-opencode.err"; }
sum() { printf %s "$1" | cksum | cut -d' ' -f1; }
check "l'interface et « run » passent en standalone avec la clé et la configuration du compte" \
  'ocr -c; grep -q "^run --standalone -c key=set sum=$(sum sk-test-key) " "$ocl"' \
  'ocr run -m modele bonjour; grep -q "^run run --standalone -m modele bonjour key=set" "$ocl"' \
  'ocr "$HOME"; grep -q "^run --standalone $HOME key=set" "$ocl"' \
  'ocr; [ "$(sed "s/.* cfg=//" "$ocl" | jq -r ".providers.litellm.settings.baseURL, (.providers.litellm.models|keys|join(\",\")), .model" | paste -sd" ")" = "https://ia.entreprise.example/v1 claude-haiku,gpt-x litellm/claude-haiku" ]'
check "les autres sous-commandes passent telles quelles, sans clé ni configuration ; jamais de service partagé" \
  'ocr models; [ "$(cat "$ocl")" = "run models key=empty sum= region= cfg=" ]' \
  'ocr session list; ! grep -q . "$ocl"' \
  'ocr; ! grep -q "^service" "$ocl" && [ ! -e "$HOME/.local/state/opencode/service.json" ]'
ocag="$HOME/.mock-opencode.agent"
check "l'interface et « run » portent le marqueur d'agent DOTFILES_AGENT=opencode, pas les autres sous-commandes ni le shell" \
  'ocr; [ "$(cat "$ocag")" = opencode ]' \
  'ocr run bonjour; [ "$(cat "$ocag")" = opencode ]' \
  'ocr models; [ -z "$(cat "$ocag")" ]' \
  '[ -z "${DOTFILES_AGENT:-}" ]'
check "une nouvelle clé est prise au lancement suivant, sans rien relancer" \
  'printf "sk-autre-key\nsk-autre-key\n\n" | secret set litellm >/dev/null 2>&1; ocr; grep -q "sum=$(sum sk-autre-key) " "$ocl"' \
  'printf "sk-test-key\nsk-test-key\n\n" | secret set litellm >/dev/null 2>&1; ocr; grep -q "sum=$(sum sk-test-key) " "$ocl"'

journey "Je choisis le compte IA : liste, défaut, changement ponctuel"
check "ia : les comptes IA, celui utilisé ici (●), et ce qu'un compte inconnu ou non IA ne peut pas devenir" \
  'out="$(dotfiles ia 2>&1)"; has "$out" "claude → litellm, opencode → litellm" && has "$out" "● litellm" && has "$out" "  bedrock "' \
  '! dotfiles ia default inconnu >/dev/null 2>&1 && ! dotfiles ia default github-perso >/dev/null 2>&1 && ! dotfiles ia use >/dev/null 2>&1' \
  '! dotfiles ia use --tool opencode litellm >/dev/null 2>&1 && ! dotfiles ia frobnicate >/dev/null 2>&1'
dotfiles ia default bedrock >/dev/null 2>&1
check "ia default : le compte des dossiers sans passerelle, pour claude comme pour opencode, et dans les réglages globaux" \
  'grep -q "^gateway_default = \"bedrock\"" "$cfg"' \
  'cl "$HOME"; clog | grep -q "usebedrock=1"' \
  '( cd "$HOME" && dotfiles-gateway opencode ) | grep -q "^bedrock$"' \
  '[ "$(jq -r ".apiKeyHelper // \"aucun\"" "$HOME/.claude/settings.json")" = aucun ]' \
  'dotfiles ia | grep -q "bedrock .*défaut"'
check "DOTFILES_GATEWAY change de compte pour une seule commande, sans rien écrire" \
  'cl "$HOME" DOTFILES_GATEWAY=litellm; clog | grep -q -- "--settings .*litellm" && clog | grep -q "usebedrock= "' \
  'cl "$HOME"; clog | grep -q "usebedrock=1"' \
  '! cl "$HOME" DOTFILES_GATEWAY=inconnu && [ ! -s "$HOME/.mock-claude.log" ]'
dotfiles ia use litellm >/dev/null 2>&1
check "ia use sans casquettes : le compte devient le défaut ; models suit le compte utilisé ici" \
  'grep -q "^gateway_default = \"litellm\"" "$cfg"' \
  '[ "$(jq -r .apiKeyHelper "$HOME/.claude/settings.json")" = "~/.local/bin/dotfiles-api-key litellm" ]' \
  '[ "$(dotfiles models | wc -l | tr -d " ")" = 3 ]'
dotfiles ia default "" >/dev/null 2>&1
check "ia default \"\" : le défaut est retiré, le compte de l'outil sert de nouveau" \
  '! grep -q "^gateway_default = \"[a-z]" "$cfg"' '( cd "$HOME" && dotfiles-gateway claude-code ) | grep -q "^litellm$"'
out="$(dotfiles doctor 2>&1)"
sed_i 's/^gateway_default = .*/gateway_default = "fantome"/' "$cfg"
out2="$(dotfiles doctor 2>&1)"
dotfiles ia default "" >/dev/null 2>&1
check "doctor : le compte IA utilisé ici pour chaque outil ; un défaut introuvable est signalé" \
  'has "$out" "Comptes IA" && has "$out" "claude-code : compte utilisé ici → litellm" && has "$out" "opencode : compte utilisé ici → litellm"' \
  'has "$out2" "Compte IA par défaut « fantome » introuvable"' \
  '[ "$(cd "$HOME" && dotfiles-gateway opencode)" = litellm ]'

journey "Robustesse et sécurité"
out="$(printf '' | secret set gitlab-jdupont glpat-FUITE-0123456789abcdef 2>&1)"; rc=$?
check "un jeton collé en argument est refusé et jamais affiché" '[ $rc != 0 ]' '! has "$out" FUITE'
check "une option sans valeur ne fait pas boucler (régression)" \
  'timeout 5 secret set gitlab-jdupont --expires >/dev/null 2>&1; [ $? != 124 ]' \
  'timeout 5 dotfiles which --type >/dev/null 2>&1; [ $? != 124 ]'
printf 'add-generic-password -a vieux-login -s dotfiles:legacy-test -w ANCIEN work-secrets.keychain-db\n' | "$SECURITY_BIN" -i
check "ancien format du trousseau : lu, remplacé, effacé (régression)" \
  '[ "$(secret get legacy-test)" = ANCIEN ]' \
  'printf "NOUVEAU-123\nNOUVEAU-123\n\n" | secret set legacy-test >/dev/null 2>&1' '[ "$(secret get legacy-test)" = NOUVEAU-123 ]' \
  'secret rm legacy-test >/dev/null 2>&1' '! secret get legacy-test >/dev/null 2>&1'
printf '#!/bin/sh\necho ancien\n' > "$HOME/.local/bin/git-credential-secret"; chmod +x "$HOME/.local/bin/git-credential-secret"
chezmoi apply >/dev/null
check "l'assistant d'identifiants n'est pas joignable comme sous-commande de git (régression #44)" \
  '[ ! -e "$HOME/.local/bin/git-credential-secret" ]' \
  '[ -z "$(ls "$HOME/.local/bin" | grep "^git-")" ]' \
  '! (cd "$HOME/workspace/github-perso" && printf "protocol=https\nhost=github.com\n\n" | git credential-secret get 2>/dev/null | grep -q password)' \
  '[ "$(cred "$HOME/workspace/github-perso" github.com)" = ghp_PERSO ]' \
  'jq -e ".permissions.deny | index(\"Bash(git credential*)\") and index(\"Bash(*/bin/security *)\")" "$HOME/.claude/settings.json" >/dev/null' \
  'jq -e "[.permissions[] | select(.effect == \"deny\") | .resource] | index(\"git credential*\") and index(\"*dotfiles-git-credential*\")" "$oc" >/dev/null'
# gh / glab (enveloppes de dotfiles) : un agent ne fait pas afficher le jeton ; refusé = rien n'est lancé
agent_guard() { # agent_guard VARIABLE=valeur… -- OUTIL ARGS… : vrai si la commande est refusée (le faux outil n'a rien affiché)
  local -a v=(); while [ "$1" != -- ]; do v+=("$1"); shift; done; shift
  [ -z "$(fn_as "$HOME/workspace/github-perso" "${v[@]}" -- "$@")" ]
}
check "un agent IA ne peut pas faire afficher le jeton par gh ou glab (Claude Code comme opencode)" \
  'agent_guard CLAUDECODE=1 -- gh auth token' 'agent_guard CLAUDECODE=1 -- gh auth git-credential get' \
  'agent_guard CLAUDECODE=1 -- gh auth status --show-token' 'agent_guard CLAUDECODE=1 -- glab auth status -t' \
  'agent_guard DOTFILES_AGENT=opencode -- gh auth token' \
  '! agent_guard CLAUDECODE=1 -- gh auth status' '! agent_guard CLAUDECODE=1 -- gh pr list' \
  '! agent_guard CLAUDECODE= -- gh auth token'
check "un agent n'utilise ni alias ni extension de gh ou glab, ni un autre hôte (régression)" \
  'agent_guard CLAUDECODE=1 -- gh alias set --shell t "printenv GH_TOKEN"' 'agent_guard CLAUDECODE=1 -- gh extension install x/y' \
  'agent_guard DOTFILES_AGENT=opencode -- gh ext list' 'agent_guard CLAUDECODE=1 -- glab alias set t x' \
  'agent_guard CLAUDECODE=1 -- gh api user --hostname autre.example' 'agent_guard CLAUDECODE=1 -- gh api --hostname=autre.example user' \
  '! agent_guard CLAUDECODE=1 -- gh api --hostname github.com user' '! agent_guard CLAUDECODE= -- gh alias list' \
  '! agent_guard CLAUDECODE= -- gh api --hostname autre.example user'
check "un agent lance gh et glab avec des dossiers de config vides, jetés ensuite (pas les alias ni les extensions de l'utilisateur)" \
  'o="$(fn_as "$HOME/workspace/github-perso" CLAUDECODE=1 -- gh cfg)"; d="${o#cfg:}"; d="${d%%|*}"; case "$d" in */dotfiles-gh.*/config) ;; *) false ;; esac && [ ! -e "${d%/config}" ]' \
  'case "$(fn_as "$HOME/workspace/github-perso" CLAUDECODE=1 -- gh cfg)" in *"|"*/dotfiles-gh.*/data) ;; *) false ;; esac' \
  'case "$(fn_as "$HOME/workspace/gitlab-jdupont" CLAUDECODE=1 -- glab cfg)" in cfg:*/dotfiles-glab.*/config) ;; *) false ;; esac' \
  '[ "$(fn_as "$HOME/workspace/github-perso" X=1 -- gh cfg)" = "cfg:|" ]'
check "garde-fous : les voies simples pour afficher un jeton sont refusées (traces git, git -c credential, chemins complets)" \
  'jq -e ".permissions.deny | (index(\"Bash(*GIT_TRACE*)\") and index(\"Bash(git -c*credential*)\") and index(\"Bash(*/bin/dotfiles-api-key*)\") and index(\"Bash(*gh auth token*)\") and index(\"Bash(*credential fill*)\"))" "$HOME/.claude/settings.json" >/dev/null' \
  'jq -e "[.permissions[] | select(.effect == \"deny\") | .resource] | (index(\"*GIT_TRACE*\") and index(\"git -c*credential*\") and index(\"*credential fill*\"))" "$oc" >/dev/null' \
  'jq -e "[.experimental.policies[].resource] | index(\"shell:*GIT_TRACE*\")" "$oc" >/dev/null'
check "doctor signale les comptes git dont les agents utilisent le jeton complet" \
  'dotfiles doctor 2>&1 | grep -q "Les agents utilisent le jeton complet de : .*github-perso"'
mkdir -p "$HOME/workspace/github-perso/projet-husky" && git -C "$HOME/workspace/github-perso/projet-husky" init -q && git -C "$HOME/workspace/github-perso/projet-husky" config core.hooksPath .husky/_
check "un dépôt dont le core.hooksPath local (husky) court-circuite gitleaks est signalé : doctor, status, barre des menus" \
  'dotfiles doctor 2>&1 | grep -q "gitleaks ne tourne pas dans 1 dépôt"' 'dotfiles doctor 2>&1 | grep -q "projet-husky .*core.hooksPath = .husky/_"' \
  '[ "$(dotfiles status --json | jq -r ".hooks_local[0].path")" = .husky/_ ]' 'dotfiles status 2>&1 | grep -q "gitleaks inactif dans 1 dépôt .*projet-husky"' \
  'dotfiles menubar refresh >/dev/null 2>&1; bash "$HOME/.config/dotfiles/swiftbar/dotfiles.5m.sh" | grep -q "^gitleaks inactif dans 1 dépôt .*param1=doctor"'
git -C "$HOME/workspace/github-perso/projet-husky" config --unset core.hooksPath
check "sans core.hooksPath local, plus rien n'est signalé" \
  'dotfiles doctor 2>&1 | grep -q "Hooks de dotfiles (gitleaks) actifs"' '[ "$(dotfiles status --json | jq ".hooks_local | length")" = 0 ]'
rm -rf "$HOME/workspace/github-perso/projet-husky"
# Expiration et droits lus chez l'hébergeur (#207) ; le faux curl en donne pour les jetons ghp_EXP… et glpat-EXP…
exf="$HOME/.local/state/dotfiles/expiry.tsv"
out="$(printf "ghp_EXPAAA\nghp_EXPAAA\n" | secret set github-perso 2>&1)"
check "secret set : l'expiration est lue chez GitHub (plus de question), les droits larges sont signalés" \
  'has "$out" "Expiration lue chez github.com : 2027-04-30"' '[ "$(awk -F"\t" "\$1 == \"github-perso\" { print \$2 }" "$exf")" = 2027-04-30 ]' \
  'has "$out" "Droits plus larges que ce dont git a besoin : delete_repo"' '! has "$out" "Date d.expiration"'
out="$(printf "glpat-EXPBBB\nglpat-EXPBBB\n" | secret set gitlab-jdupont 2>&1)"
check "secret set : GitLab donne aussi l'expiration et les droits du jeton" \
  'has "$out" "Expiration lue chez gitlab.entreprise.example : 2027-05-31"' 'has "$out" "Droits du jeton : api,read_repository"' \
  '[ "$(awk -F"\t" "\$1 == \"gitlab-jdupont\" { print \$2 }" "$exf")" = 2027-05-31 ]'
sed -i.bak 's/^github-perso\t2027-04-30/github-perso\t2026-12-31/' "$exf"; rm -f "$exf.bak"
out="$(dotfiles doctor 2>&1)"
check "doctor : une date notée à la main qui diffère de celle de l'hébergeur est corrigée ; les droits larges sont signalés" \
  'has "$out" "github-perso : expiration notée 2026-12-31, github.com dit 2027-04-30 → corrigée"' \
  '[ "$(awk -F"\t" "\$1 == \"github-perso\" { print \$2 }" "$exf")" = 2027-04-30 ]' 'has "$out" "gitlab-jdupont : droits plus larges que ce dont git a besoin (api)"'
# Renouveler un jeton (#209)
: > "$HOME/.mock-curl.log"; out="$(printf "o\n" | dotfiles token renew gitlab-jdupont --expires 2027-09-30 2>&1)"
check "token renew (GitLab, droit api) : rotation par l'API, nouveau jeton au trousseau jamais affiché, nouvelle échéance" \
  '[ "$(secret get gitlab-jdupont)" = glpat-ROTNOUVEAU ]' '! has "$out" "ROTNOUVEAU"' \
  'grep -q "^POST https://gitlab.entreprise.example/api/v4/personal_access_tokens/self/rotate glpat-" "$HOME/.mock-curl.log"' \
  '[ "$(awk -F"\t" "\$1 == \"gitlab-jdupont\" { print \$2 }" "$exf")" = 2027-09-30 ]' \
  '[ "$(dotfiles status --json | jq ".tokens | map(select(.name == \"gitlab-jdupont\" or .name == \"bedrock\")) | map(.renew) | sort")" = "$(printf "[\n  false,\n  true\n]")" ]'
out="$(printf "ghp_PERSO\nghp_PERSO\n2027-01-15\n" | dotfiles token renew github-perso 2>&1)"
check "token renew (GitHub) : page de création pré-remplie avec les mêmes droits, saisie masquée, test, rappel de révoquer l'ancien" \
  'has "$out" "github.com/settings/tokens/new?description=dotfiles-github-perso&scopes=repo,delete_repo"' \
  '[ "$(secret get github-perso)" = ghp_PERSO ]' 'has "$out" "jeton accepté"' 'has "$out" "Révoque l.ancien : https://github.com/settings/"'
printf "github_pat_ANCIEN\ngithub_pat_ANCIEN\n2027-01-15\n" | secret set github-perso >/dev/null 2>&1
out="$(printf "github_pat_NOUVEAU\ngithub_pat_NOUVEAU\n2027-03-15\n" | dotfiles token renew github-perso 2>&1)"
check "token renew (GitHub fine-grained) : la page de création arrive pré-remplie (nom, propriétaire, 90 jours, droits de git et gh), pas vierge" \
  'has "$out" "github.com/settings/personal-access-tokens/new?name=dotfiles-github-perso&description=Renouvel%C3%A9+par+dotfiles&expires_in=90&target_name="' \
  'has "$out" "&contents=write&pull_requests=write&issues=write"' 'has "$out" "choisis les dépôts"' '[ "$(secret get github-perso)" = github_pat_NOUVEAU ]'
out="$(printf "github_pat_TRENTE\ngithub_pat_TRENTE\n%s\n" "$(date_plus 30)" | dotfiles token renew github-perso --expires "$(date_plus 30)" 2>&1)"
check "token renew --expires (GitHub fine-grained) : la durée demandée part dans la page pré-remplie, au lieu d'être ignorée (régression)" \
  'has "$out" "&expires_in=30&"' 'has "$out" "durée (30 jours)"' '[ "$(secret get github-perso)" = github_pat_TRENTE ]'
check "token renew --expires (GitHub) : une date passée ou au-delà de 366 jours est refusée, rien ne change" \
  '! dotfiles token renew github-perso --expires "$(date_plus -1)" >/dev/null 2>&1' \
  'o="$(dotfiles token renew github-perso --expires "$(date_plus 400)" 2>&1)"; [ $? != 0 ] && has "$o" "366 jours"' '[ "$(secret get github-perso)" = github_pat_TRENTE ]'
printf "ghp_PERSO\nghp_PERSO\n2027-01-15\n" | secret set github-perso >/dev/null 2>&1
out="$(printf "ghp_PERSO\nghp_PERSO\n%s\n" "$(date_plus 30)" | dotfiles token renew github-perso --expires "$(date_plus 30)" 2>&1)"
check "token renew --expires (GitHub classique) : la page ne se pré-remplit pas, on me dit de choisir cette date dessus" \
  'has "$out" "Choisis l.expiration sur la page ($(date_plus 30))"' 'has "$out" "settings/tokens/new?"'
printf "ghp_PERSO\nghp_PERSO\n2027-01-15\n" | secret set github-perso >/dev/null 2>&1
echo 500 > "$HOME/.mock-http-code"; d500="$(dotfiles doctor 2>&1)"; echo 302 > "$HOME/.mock-http-code"; d302="$(dotfiles doctor 2>&1)"; rm -f "$HOME/.mock-http-code"
check "doctor : un serveur en erreur (5xx) ou une redirection vers une connexion est nommé tel quel, le jeton n'est pas mis en cause" \
  'has "$d500" "gitlab-jdupont : serveur en erreur (500) sur https://gitlab.entreprise.example : le jeton n.est pas en cause"' '! has "$d500" "réponse inattendue"' \
  'has "$d302" "redirigé (302) par https://gitlab.entreprise.example, souvent vers une page de connexion"'
# Mode incident (#210) : un compte sauté, un autre remplacé à la main ; tout est reverrouillé à la fin
printf '%s\tgitlab-jdupont\tclaude\n' "$(date +%Y-%m-%dT%H:%M:%S)" >> "$HOME/.local/state/dotfiles/acces.log"
out="$(printf 'n\no\nABSKbedrock+key/2=\nABSKbedrock+key/2=\n%s\n' "$(date_plus 5)" | dotfiles incident gitlab-jdupont bedrock 2>&1)"
check "incident : verrouille tout, montre qui a lu chaque jeton et où le révoquer, remplace avec mon accord, reverrouille (#210)" \
  'has "$out" "Mode incident"' 'has "$out" "1. Trousseaux verrouillés"' 'has "$out" "4. Trousseaux reverrouillés"' \
  'ls "$HOME/.mock-kc"/.locked-* >/dev/null 2>&1' \
  'has "$out" "révocation : https://gitlab.entreprise.example/-/user_settings/personal_access_tokens"' 'has "$out" "lu par claude : "' \
  'rm -f "$HOME/.mock-kc"/.locked-*; [ "$(secret get bedrock)" = "ABSKbedrock+key/2=" ]' \
  'has "$out" "Remplacés : bedrock"' 'has "$out" "Pas encore remplacés : gitlab-jdupont"' '! has "$out" "ABSKbedrock+key/2"'
rm -f "$HOME/.mock-kc"/.locked-*
printf 'ABSKbedrock+key/1=\nABSKbedrock+key/1=\n%s\n' "$(date_plus 5)" | secret set bedrock >/dev/null 2>&1
printf "glpat-AAA\nglpat-AAA\n2027-02-01\n" | secret set gitlab-jdupont >/dev/null 2>&1
out="$(printf "o\nglpat-AAA\nglpat-AAA\n2027-02-01\n" | dotfiles token renew gitlab-jdupont 2>&1)"
check "token renew (GitLab sans le droit) : rien n'est révoqué, renouvellement guidé avec self_rotate en plus" \
  'has "$out" "ni le droit api ni self_rotate"' 'has "$out" "personal_access_tokens?name=dotfiles-gitlab-jdupont&scopes=read_repository,write_repository,self_rotate"' \
  '[ "$(secret get gitlab-jdupont)" = glpat-AAA ]'
printf "ghp_PERSO\nghp_PERSO\n2027-01-15\n" | secret set github-perso >/dev/null 2>&1
printf "glpat-AAA\nglpat-AAA\n2027-02-01\n" | secret set gitlab-jdupont >/dev/null 2>&1
check "un jeton dont l'hébergeur ne dit rien : la date se demande toujours" \
  '[ "$(awk -F"\t" "\$1 == \"github-perso\" { print \$2 }" "$exf")" = 2027-01-15 ]'
# Journal d'accès (#208)
alog="$HOME/.local/state/dotfiles/acces.log"; rm -f "$alog"
cred "$HOME/workspace/github-perso" github.com >/dev/null; CLAUDECODE=1 cred "$HOME/workspace/github-perso" github.com >/dev/null
fn_as "$HOME/workspace/github-perso" CLAUDECODE=1 -- gh api user >/dev/null; fn_as "$HOME/workspace/github-perso" DOTFILES_AGENT=opencode -- gh pr list >/dev/null
check "journal d'accès : chaque lecture de jeton par git ou gh est notée (appelant, usage, dossier), jamais la valeur" \
  'grep -q "	github-perso	humain	git github.com	$HOME/workspace/github-perso$" "$alog"' \
  'grep -q "	github-perso	claude	git github.com	" "$alog"' 'grep -q "	github-perso	claude	gh api	" "$alog"' \
  'grep -q "	github-perso	opencode	gh pr	" "$alog"' '! grep -q "ghp_PERSO" "$alog"'
out="$(secret journal 2>&1)"
check "secret journal : lectures du jour groupées par appelant et par jeton" \
  'has "$out" "claude .*github-perso .* 2 .*git 1 · gh 1"' 'has "$out" "opencode .*github-perso .* 1"' \
  'has "$out" "Par des agents : .*claude 2"' 'has "$out" "par toi : 1"' \
  '[ "$(secret journal --brut | wc -l)" = 4 ]' '! secret journal --annee >/dev/null 2>&1'
check "status et la barre des menus : les lectures de jetons par des agents aujourd'hui" \
  'st; [ "$(js "[.agent_reads[] | select(.who == \"claude\" and .name == \"github-perso\") | .n] | add")" = 2 ]' \
  'dotfiles status 2>&1 | grep -q "lus par des agents aujourd.*hui : .*claude → github-perso ×2"' \
  'dotfiles menubar refresh >/dev/null 2>&1; bash "$HOME/.config/dotfiles/swiftbar/dotfiles.5m.sh" | grep -q "^Agents : 3 lectures de jeton aujourd"'
printf '2025-01-01T10:00:00\tvieux\thumain\tgit x\t/tmp\n' | cat - "$alog" > "$T/a.log" && mv "$T/a.log" "$alog"; rm -f "$HOME/.local/state/dotfiles/acces.pruned"
cred "$HOME/workspace/github-perso" github.com >/dev/null
check "journal d'accès : les lignes de plus de 30 jours partent ; DOTFILES_NO_ACCESS_LOG coupe le journal" \
  '! grep -q "	vieux	" "$alog"' 'n="$(wc -l < "$alog")"; DOTFILES_NO_ACCESS_LOG=1 cred "$HOME/workspace/github-perso" github.com >/dev/null; [ "$(wc -l < "$alog")" = "$n" ]'
check "un refus du serveur git est expliqué" \
  '(cd "$HOME/workspace/github-perso" && printf "protocol=https\nhost=github.com\n\n" | dotfiles-git-credential erase 2>&1) | grep -q "secret set github-perso"'
check "doctor teste chaque jeton en ligne" \
  'dotfiles doctor 2>&1 | grep -q "github-perso : jeton accepté"' \
  'printf "ghp_MAUVAIS\nghp_MAUVAIS\n\n" | secret set github-perso >/dev/null 2>&1' \
  'dotfiles doctor 2>&1 | grep -q "github-perso : jeton REFUSÉ"' \
  'printf "ghp_PERSO\nghp_PERSO\n2027-01-15\n" | secret set github-perso >/dev/null 2>&1'
check "set login change l'identifiant git ; un hôte invalide est refusé" \
  'dotfiles set account github-perso login jd-renomme >/dev/null 2>&1' \
  '[ "$(cd "$HOME/workspace/github-perso" && printf "protocol=https\nhost=github.com\n\n" | git credential fill 2>/dev/null | sed -n "s/^username=//p")" = jd-renomme ]' \
  '! dotfiles set account github-perso host https://github.com/ >/dev/null 2>&1'
mkdir -p "$T/hors-workspace/projet"
python3 -c "import sys,re;p=sys.argv[1];t=open(p).read();open(p,'w').write(re.sub(r'(?m)^(gitlab-jdupont\t.*)\t[^\t]*\$',lambda m:m.group(1)+'\t'+sys.argv[2],t))" "$HOME/.config/dotfiles/accounts.tsv" "$T/hors-workspace"
printf 'o\no\ngitlab-jdupont\n' | dotfiles account remove gitlab-jdupont >/dev/null 2>&1
check "jamais de suppression hors du dossier de travail" '[ -d "$T/hors-workspace/projet" ]'
mkdir -p "$T/vieux" "$T/neuf"
printf '#!/bin/sh\necho 2.1.9\n' > "$T/vieux/opencode"; printf '#!/bin/sh\necho "1.0.40 (Claude Code)"\n' > "$T/vieux/claude"
printf '#!/bin/sh\necho 2.10.0\n' > "$T/neuf/opencode"; printf '#!/bin/sh\necho "2.1.300 (Claude Code)"\n' > "$T/neuf/claude"
chmod +x "$T"/vieux/* "$T"/neuf/*
out="$(dotfiles doctor --rapport 2>/dev/null)"
check "doctor --rapport : versions et diagnostic à coller, sans compte, login, email, nom, hôte interne ni chemin personnel (#223)" \
  'has "$out" "## dotfiles doctor --rapport"' 'has "$out" "Comptes : 1 bedrock, 1 github, 1 litellm"' 'has "$out" "<github-1> : jeton accepté"' 'has "$out" "Diagnostic de dotfiles" || has "$out" "Version"' \
  '! has "$out" "jdupont"' '! has "$out" "entreprise.example"' '! has "$out" "Jean Dupont"' '! has "$out" "github-perso"' \
  '! printf "%s" "$out" | grep -qF "$HOME"' '! printf "%s" "$out" | grep -Eq "$(head -1 "$HOME/.local/lib/dotfiles/secret-pattern")"'
check "doctor : un outil plus ancien que la version demandée est signalé, avec la raison et la commande (#203)" \
  'w="$(PATH="$T/vieux:$PATH" dotfiles doctor --json | jq -r ".warnings[]")"; has "$w" "opencode 2.1.9 : dotfiles demande 2.2.3 pour les garde-fous globaux .* → dotfiles upgrade opencode" && has "$w" "claude 1.0.40 : dotfiles demande 1.0.62 .* → dotfiles upgrade claude-code"' \
  '! PATH="$T/neuf:$PATH" dotfiles doctor --json | jq -e ".warnings[] | select(test(\"dotfiles demande\"))" >/dev/null'
check "doctor signale une version installée différente du dépôt" \
  'dotfiles doctor 2>&1 | grep -q "✓ $(dotfiles version)"' \
  'echo 0000000 > "$HOME/.config/dotfiles/version"' 'dotfiles doctor 2>&1 | grep -q "Installée : 0000000, dépôt : .* → dotfiles update"' \
  'chezmoi apply >/dev/null 2>&1' '[ "$(dotfiles version)" = "$(git -C "$REPO" rev-parse --short HEAD)" ]'
check "doctor, status et le menu signalent un fichier de dotfiles modifié hors du dépôt ; chezmoi apply le remet" \
  'dotfiles doctor 2>&1 | grep -q "Commandes et bibliothèque conformes au dépôt"' \
  'st; [ "$(js .updates.dotfiles.modified)" = false ]' \
  'echo "# ajout d un agent" >> "$HOME/.local/lib/dotfiles/common.sh"' \
  'dotfiles doctor 2>&1 | grep -q "différentes du dépôt .* → chezmoi diff"' \
  'st; [ "$(js .updates.dotfiles.modified)" = true ] && [ "$(js .level)" != ok ]' \
  'dotfiles menubar refresh >/dev/null 2>&1; bash "$HOME/.config/dotfiles/swiftbar/dotfiles.5m.sh" | grep -q "^Fichiers de dotfiles modifiés .*param1=doctor"' \
  'chezmoi apply >/dev/null 2>&1' 'st; [ "$(js .updates.dotfiles.modified)" = false ]'
check "mes réglages git perso sont inclus en dernier" \
  '[ "$(git config --global --show-origin --get-all include.path | tail -1 | cut -f2)" = "~/.gitconfig.local" ]'

journey "Je clone et je range mes dépôts au bon endroit (dotfiles clone, move)"
printf 'github\n\nautre-login\ngithub-asso\n\njean@asso.example\nghp_ASSO\nghp_ASSO\n\n' | dotfiles account add >/dev/null 2>&1
printf 'gitlab\ngitlab.entreprise.example\njdupont\ngitlab-jdupont\n\njean@entreprise.example\nglpat-AAA\nglpat-AAA\n2027-02-01\n' | dotfiles account add >/dev/null 2>&1
for r in remotes/jd-renomme/depot-clone remotes/autre-login/site remotes/inconnu/x gl/groupe/sous/app; do
  git init -q --bare "$T/$r.git"; git clone -q "$T/$r.git" "$T/seed-c" 2>/dev/null
  (cd "$T/seed-c" && echo a > a && git add a && git -c user.name=t -c user.email=t@t.example commit -qm a && git push -q origin HEAD) ; rm -rf "$T/seed-c"
done
gclone() { GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0="url.file://$T/remotes/.insteadOf" GIT_CONFIG_VALUE_0="https://github.com/" \
  GIT_CONFIG_KEY_1="url.file://$T/gl/.insteadOf" GIT_CONFIG_VALUE_1="https://gitlab.entreprise.example/" dotfiles clone "$@" 2>&1; }
out="$(gclone https://github.com/jd-renomme/depot-clone)"
check "clone : le dépôt va dans le dossier du compte dont l'identifiant est le propriétaire, et dit ce qui s'applique" \
  '[ -f "$HOME/workspace/github-perso/depot-clone/a" ]' 'has "$out" "Compte .*github-perso"' 'has "$out" "Identité .*jean@perso.example"' \
  '[ "$(git -C "$HOME/workspace/github-perso/depot-clone" config user.email)" = jean@perso.example ]'
out="$(gclone git@github.com:autre-login/site.git)"
check "clone : adresse SSH clonée en https (jeton du trousseau), dans le compte du bon propriétaire" \
  '[ -d "$HOME/workspace/github-asso/site/.git" ]' 'has "$out" "Cloné en https"' \
  '[ "$(git -C "$HOME/workspace/github-asso/site" remote get-url origin)" = https://github.com/autre-login/site.git ]'
out="$(printf '2\n' | gclone inconnu/x)"
check "clone : propriétaire inconnu avec plusieurs comptes sur l'hôte → la liste est proposée" \
  'has "$out" "Plusieurs comptes pour github.com"' '[ -d "$HOME/workspace/github-asso/x/.git" ]'
out="$(gclone https://gitlab.entreprise.example/groupe/sous/app.git --compte gitlab-jdupont)"
check "clone : sous-groupe GitLab et --compte" '[ -d "$HOME/workspace/gitlab-jdupont/app/.git" ]'
check "clone : refus clairs (déjà là, hôte sans compte, adresse invalide, compte d'un autre hôte)" \
  'has "$(gclone https://github.com/jd-renomme/depot-clone)" "Existe déjà"' \
  'has "$(gclone https://autre.example/a/b)" "Aucun compte pour autre.example"' \
  'has "$(gclone "https://github.com/../x")" "Adresse non reconnue"' 'has "$(gclone pas-une-adresse)" "Adresse non reconnue"' \
  'has "$(gclone https://github.com/a/b --compte gitlab-jdupont)" "pas un compte git de github.com"'
mkdir -p "$T/ailleurs/outil" && git -C "$T/ailleurs/outil" init -q && (cd "$T/ailleurs/outil" && echo a > a && git add a && git -c user.name=t -c user.email=t@t.example commit -qm a)
echo brouillon > "$T/ailleurs/outil/b"
out="$(printf '\n' | dotfiles move "$T/ailleurs/outil" github-perso 2>&1)"
check "move : du travail en cours est montré, et la réponse par défaut est alors non" \
  'has "$out" "Travail en cours : 1 fichier modifié"' '[ -d "$T/ailleurs/outil" ]' 'has "$out" "Rien n.est changé"'
out="$(dotfiles move "$T/ailleurs/outil" github-perso -y 2>&1)"
check "move -y : déplacé tel quel, avec la nouvelle identité" \
  '[ ! -e "$T/ailleurs/outil" ] && [ -f "$HOME/workspace/github-perso/outil/b" ]' 'has "$out" "Identité .*jean@perso.example"' \
  'has "$out" "gardent leur ancienne identité"'
mkdir -p "$T/ailleurs/autre/sous" && git -C "$T/ailleurs/autre" init -q
check "move : refuse un sous-dossier, un dépôt déjà rangé, un compte inconnu" \
  'has "$(dotfiles move "$T/ailleurs/autre/sous" github-perso -y 2>&1)" "donne sa racine"' \
  'has "$(dotfiles move "$HOME/workspace/github-perso/outil" github-perso -y 2>&1)" "Déjà dans le dossier"' \
  'has "$(dotfiles move "$T/ailleurs/autre" nimporte -y 2>&1)" "Compte git inconnu"'
rm -rf "$HOME/workspace/github-perso/depot-clone" "$HOME/workspace/github-perso/outil" "$HOME/workspace/github-asso/site" "$HOME/workspace/github-asso/x" "$HOME/workspace/gitlab-jdupont/app" "$T/ailleurs"
printf 'o\no\n' | dotfiles account remove github-asso >/dev/null 2>&1; printf 'o\no\n' | dotfiles account remove gitlab-jdupont >/dev/null 2>&1
check "après : les comptes du parcours sont retirés" '! grep -q "github-asso\|gitlab-jdupont" "$HOME/.config/dotfiles/accounts.tsv"'

journey "Mes jetons sensibles demandent confirmation, le trousseau se verrouille vite"
kcd="$HOME/.mock-kc"
printf 'plain_tok_1\nplain_tok_1\n\n' | secret set jeton-simple >/dev/null 2>&1
printf 'cfm_tok_1\ncfm_tok_1\n\n' | secret set jeton-admin --confirm >/dev/null 2>&1
check "set --confirm : aucune application de confiance, macOS demande à chaque lecture ; le mode est noté dans la liste" \
  '[ -n "$(ls -A "$kcd"/.confirm-* 2>/dev/null)" ]' \
  'secret list | grep -q "jeton-admin.*confirmation à chaque lecture"' \
  '! secret list | grep "jeton-simple" | grep -q confirmation'
: > "$kcd/.reads-confirm"
check "lire un jeton --confirm passe par la confirmation ; un jeton ordinaire non ; un refus ne livre rien" \
  '[ "$(secret get jeton-admin)" = cfm_tok_1 ]' 'grep -q "jeton-admin" "$kcd/.reads-confirm"' \
  '[ "$(secret get jeton-simple)" = plain_tok_1 ]' '! grep -q "jeton-simple" "$kcd/.reads-confirm"' \
  'out="$(MOCK_KC_DENY=1 secret get jeton-admin 2>&1)"; [ $? != 0 ] && ! has "$out" "cfm_tok"'
printf 'cfm_tok_2\ncfm_tok_2\n\n' | secret set jeton-admin >/dev/null 2>&1
check "set sans option : la valeur change, le mode confirmation est conservé" \
  '[ "$(secret get jeton-admin)" = cfm_tok_2 ]' 'secret list | grep -q "jeton-admin.*confirmation"' '[ -n "$(ls -A "$kcd"/.confirm-* 2>/dev/null)" ]'
printf 'cfm_tok_3\ncfm_tok_3\n\n' | secret set jeton-admin --no-confirm >/dev/null 2>&1
check "set --no-confirm : retour à la lecture sans invite, valeur à jour, un seul exemplaire" \
  '[ "$(secret get jeton-admin)" = cfm_tok_3 ]' '! secret list | grep jeton-admin | grep -q confirmation' \
  '[ -z "$(ls -A "$kcd"/.confirm-* 2>/dev/null)" ]' '[ "$(ls "$kcd" | grep -c "@@jeton-admin$")" = 1 ]'
printf 'bascule_tok_1\nbascule_tok_1\n2027-05-01\n' | secret set jeton-bascule >/dev/null 2>&1
secret confirm jeton-bascule on >/dev/null 2>&1
check "confirm on : le jeton déjà enregistré passe en confirmation à chaque lecture, sans être ressaisi, expiration gardée" \
  '[ "$(secret get jeton-bascule)" = bascule_tok_1 ]' \
  'secret list | grep jeton-bascule | grep -q "2027-05-01.*confirmation"' \
  '[ -n "$(ls -A "$kcd"/.confirm-* 2>/dev/null)" ]' '[ "$(ls "$kcd" | grep -c "@@jeton-bascule$")" = 1 ]'
check "confirm : un refus de lecture ne change rien et ne perd pas le jeton ; déjà dans ce mode : sans effet" \
  '! MOCK_KC_DENY=1 secret confirm jeton-bascule off >/dev/null 2>&1' \
  'secret list | grep jeton-bascule | grep -q confirmation' '[ "$(secret get jeton-bascule)" = bascule_tok_1 ]' \
  'secret confirm jeton-bascule on 2>&1 | grep -q "déjà une confirmation"'
secret confirm jeton-bascule off >/dev/null 2>&1
check "confirm off : retour à la lecture sans invite, même jeton, un seul exemplaire" \
  '[ "$(secret get jeton-bascule)" = bascule_tok_1 ]' '! secret list | grep jeton-bascule | grep -q confirmation' \
  'secret list | grep jeton-bascule | grep -q 2027-05-01' '[ -z "$(ls -A "$kcd"/.confirm-* 2>/dev/null)" ]' \
  '[ "$(ls "$kcd" | grep -c "@@jeton-bascule$")" = 1 ]'
check "confirm : usage, valeur et secret inconnu refusés" \
  '! secret confirm >/dev/null 2>&1' '! secret confirm jeton-bascule peut-etre >/dev/null 2>&1' '! secret confirm inconnu-total on >/dev/null 2>&1'
secret rm jeton-bascule >/dev/null 2>&1
check "le jeton n'apparaît jamais dans la ligne de commande de security" \
  '[ -s "$kcd/.argv" ]' '! grep -q "cfm_tok\|plain_tok" "$kcd/.argv"'
out="$(secret timeout 2>&1)"
check "secret timeout : 15 minutes par défaut" 'has "$out" "réglé : 15 min"' 'has "$out" "work-secrets : 15 min"'
echo 3600 > "$kcd/.timeout-work-secrets.keychain-db"
check "secret timeout : un trousseau resté à 1 h est signalé" 'secret timeout 2>&1 | grep -q "60 min, pas 15 → secret timeout 15"'
out="$(secret timeout 5 2>&1)"
check "secret timeout 5 : appliqué à tous les trousseaux dotfiles et retenu pour les suivants" \
  'has "$out" "verrouillage après 5 min"' '[ "$(cat "$kcd/.timeout-work-secrets.keychain-db")" = 300 ]' '[ "$(cat "$HOME/.config/dotfiles/keychain-timeout")" = 5 ]' \
  'secret timeout 2>&1 | grep -q "réglé : 5 min"'
check "secret timeout : valeurs absurdes refusées" \
  '! secret timeout 0 >/dev/null 2>&1' '! secret timeout abc >/dev/null 2>&1' '! secret timeout 5000 >/dev/null 2>&1' '[ "$(cat "$HOME/.config/dotfiles/keychain-timeout")" = 5 ]'
secret timeout 15 >/dev/null 2>&1; secret rm jeton-admin >/dev/null 2>&1; secret rm jeton-simple >/dev/null 2>&1

journey "Je branche un modèle local (LM Studio, Ollama) : sans clé, avec son vrai contexte (#167, ADR 0018)"
printf 'http://127.0.0.1:1234\nlmstudio\n\n' | dotfiles account add --type litellm --no-apply >/dev/null 2>&1
dotfiles set account lmstudio models qwen3-coder >/dev/null 2>&1
check "compte ajouté sans clé : rien au trousseau, une clé factice pour l'outil" \
  'grep -q "^url = \"http://127.0.0.1:1234\"" "$cfg"' '! secret get lmstudio >/dev/null 2>&1' \
  '[ "$(dotfiles-api-key lmstudio)" = local ]' '[ "$(ANTHROPIC_BASE_URL=http://127.0.0.1:1234 dotfiles-api-key lmstudio)" = local ]'
oc_l() { DOTFILES_GATEWAY=lmstudio dotfiles-gateway opencode --launch 2>"$T/gw.err" | cut -d"$(printf '\037')" -f3; }
check "sans context déclaré : la règle d'avant ; avec, la limite telle quelle, sans plancher de 200 000" \
  '[ "$(oc_l | jq -c ".providers[\"litellm-lmstudio\"].models.\"qwen3-coder\".limit")" = null ]' \
  'dotfiles set account lmstudio context 32768 >/dev/null 2>&1 && grep -q "^context = \"32768\"" "$cfg"' \
  '[ "$(oc_l | jq -c ".providers[\"litellm-lmstudio\"].models.\"qwen3-coder\".limit")" = "{\"context\":32768,\"output\":8192}" ]' \
  '! dotfiles set account lmstudio context beaucoup >/dev/null 2>&1'
check "étiquette « Local », cache et small_model ignorés avec un avertissement ; serveur qui répond : rien à dire" \
  '[ "$(oc_l | jq -r ".providers[\"litellm-lmstudio\"].name")" = Local ] && ! grep -q "ne répond pas" "$T/gw.err"' \
  'dotfiles set tool opencode cache on >/dev/null 2>&1; oc_l >/dev/null; grep -q "serveur local : small_model et cache n.y servent pas" "$T/gw.err"' \
  '[ "$(DOTFILES_GATEWAY=litellm dotfiles-gateway opencode --launch | cut -d"$(printf "\037")" -f3 | jq -r ".providers[].name")" = LiteLLM ]'
dotfiles set account lmstudio url http://127.0.0.1:9 >/dev/null 2>&1
check "serveur local arrêté : le lancement dit comment le démarrer" \
  'oc_l >/dev/null; grep -q "ne répond pas" "$T/gw.err"'
printf 'o\n' | dotfiles account remove lmstudio >/dev/null 2>&1; unset -f oc_l

journey "J'active les hooks husky d'un projet sans rien changer à ce qu'il versionne, gitleaks compris (ADR 0017)"
hk="$HOME/workspace/github-perso/projet-hooks"
mkdir -p "$hk/.husky" && git -C "$hk" init -q
printf '{"devDependencies":{"husky":"^9.1.7"}}\n' > "$hk/package.json"
printf 'echo projet >> "$HOME/husky-ran"\n' > "$hk/.husky/pre-commit"
printf 'cat > "$HOME/husky-push-in"\n' > "$hk/.husky/pre-push"
git -C "$hk" add -A && git -C "$hk" commit -qm init >/dev/null 2>&1
printf '#!/bin/sh\necho chaine >> "$HOME/husky-ran"\n' > "$hk/.git/hooks/pre-commit"; chmod +x "$hk/.git/hooks/pre-commit"
check "le relais est posé par dotfiles ; un projet husky jamais activé est signalé, avec la commande" \
  'grep -q "ADR 0017" "$HOME/.config/husky/init.sh"' \
  'o="$(dotfiles doctor 2>&1)"; has "$o" "Hooks husky inactifs" && has "$o" "dotfiles hooks activer $hk"' \
  'dotfiles hooks | grep -q "projet-hooks : hooks husky inactifs"'
check "refus : pas de husky, husky 8" \
  'mkdir -p "$T/sans-husky" && git -C "$T/sans-husky" init -q && ! dotfiles hooks activer "$T/sans-husky" >/dev/null 2>&1' \
  'cp -R "$hk" "$T/h8" && printf "{\"devDependencies\":{\"husky\":\"^8.0.3\"}}\n" > "$T/h8/package.json" && o="$(dotfiles hooks activer "$T/h8" 2>&1)"; [ $? != 0 ] && has "$o" "husky 8" && [ -z "$(git -C "$T/h8" config --local core.hooksPath)" ]'
out="$(dotfiles hooks activer "$hk" 2>&1)"
check "activer : husky pour ce projet seulement (mise.local.toml), rien de nouveau pour git" \
  '[ "$(git -C "$hk" config --local core.hooksPath)" = .husky/_ ]' \
  'grep -q "\"npm:husky\" = \"9\"" "$hk/mise.local.toml"' 'grep -qx "mise.local.toml" "$hk/.git/info/exclude"' \
  '[ -z "$(git -C "$hk" status --porcelain)" ]' 'has "$out" "Hooks du projet actifs"'
rm -f "$HOME/husky-ran"
out="$(cd "$hk" && echo a > f && git add f && git commit -qm f 2>&1)"
check "un commit passe par le hook de dotfiles (gitleaks) puis celui du projet, sans la chaîne vers .git/hooks" \
  'has "$out" "gitleaks absent"' '[ "$(cat "$HOME/husky-ran")" = projet ]' '[ "$(git -C "$hk" log -1 --format=%s)" = f ]'
mkdir -p "$T/fakegl" && printf '#!/bin/sh\nexit 1\n' > "$T/fakegl/gitleaks" && chmod +x "$T/fakegl/gitleaks"
rm -f "$HOME/husky-ran"
check "gitleaks refuse : le commit est bloqué avant le hook du projet" \
  '! (cd "$hk" && echo b > g && git add g && PATH="$T/fakegl:$PATH" git commit -qm g >/dev/null 2>&1)' '[ ! -f "$HOME/husky-ran" ]' \
  '(cd "$hk" && git reset -q g && rm -f g)'
check "pre-push : le hook du projet reçoit son entrée intacte, malgré le relais" \
  '(cd "$hk" && printf "refs/heads/main 1 refs/heads/main 0\n" | .husky/_/pre-push origin https://x.example/r.git) && [ "$(cat "$HOME/husky-push-in")" = "refs/heads/main 1 refs/heads/main 0" ]'
check "doctor ne signale plus ce dépôt : gitleaks y tourne par le relais" \
  '! dotfiles doctor 2>&1 | grep -q "projet-hooks"' 'dotfiles hooks | grep -q "projet-hooks  husky actif, gitleaks relayé"' \
  '[ "$(dotfiles status --json | jq ".hooks_local | length")" = 0 ]'
mv "$hk/.husky/pre-commit" "$T/pc"
check "husky actif sans .husky/pre-commit : signalé (rien ne tourne au commit)" \
  'dotfiles doctor 2>&1 | grep -q "husky sans .husky/pre-commit"'
mv "$T/pc" "$hk/.husky/pre-commit"
printf 'npx lint-staged\n' >> "$hk/.husky/pre-commit"
check "des hooks qui lancent npx sans node_modules (projet conteneurisé) : averti" \
  'has "$(dotfiles hooks activer "$hk" 2>&1)" "ils échoueront"'
git -C "$hk" checkout -q -- .husky/pre-commit
dotfiles hooks activer "$hk" --retirer >/dev/null 2>&1
check "--retirer défait tout ce qu'il a posé" \
  '[ -z "$(git -C "$hk" config --local core.hooksPath)" ]' '[ ! -f "$hk/mise.local.toml" ]' \
  '! grep -q "mise.local.toml" "$hk/.git/info/exclude"' '[ -z "$(git -C "$hk" status --porcelain)" ]'
xdg="$T/xdg"; out="$(XDG_CONFIG_HOME="$xdg" dotfiles hooks activer "$hk" 2>&1)"
check "XDG_CONFIG_HOME ailleurs (husky y cherche le relais) : activer y lie le relais, gitleaks passe toujours (régression)" \
  '[ -L "$xdg/husky/init.sh" ] && [ "$(readlink "$xdg/husky/init.sh")" = "$HOME/.config/husky/init.sh" ]' 'has "$out" "Hooks du projet actifs"' \
  'o="$(cd "$hk" && echo c > h && git add h && XDG_CONFIG_HOME="$xdg" git commit -qm h 2>&1)"; has "$o" "gitleaks absent"'
dotfiles hooks activer "$hk" --retirer >/dev/null 2>&1
rm -rf "$hk" "$HOME/husky-ran" "$HOME/husky-push-in"

journey "J'accède à mes images Docker privées (ghcr.io)"
dk="$HOME/.docker/config.json"; mkdir -p "$HOME/.docker"
echo '{"credsStore":"desktop","auths":{"autre.example":{}}}' > "$dk"
mkdir -p "$HOME/workspace/github-perso/app" "$HOME/workspace/gitlab-jdupont/app"
dcred() { (cd "$1" && printf '%s\n' "${2:-ghcr.io}" | docker-credential-dotfiles get 2>/dev/null); }
# Compte lié au dossier github-perso (proposé par défaut), jeton classic read:packages
printf 'ghcr.io\n\n\n\nghp_PKGperso\nghp_PKGperso\n2027-06-30\n' | dotfiles account add --type ghcr >/dev/null 2>&1
check "le compte ghcr se lie par défaut au dossier du compte GitHub" \
  'py "assert {\"name\":\"github-perso-ghcr\",\"type\":\"ghcr\",\"host\":\"ghcr.io\",\"login\":\"jd-renomme\",\"link\":\"github-perso\"} in d[\"data\"][\"accounts\"]"'
check "docker passe par dotfiles pour ghcr.io, mes autres réglages Docker sont gardés" \
  '[ "$(jq -c "[.credsStore, .credHelpers, (.auths|keys)]" "$dk")" = "[\"desktop\",{\"ghcr.io\":\"dotfiles\"},[\"autre.example\"]]" ]' \
  '[ -f "$dk.dotfiles-bak" ]'
check "le jeton est fourni dans le dossier lié, et seulement pour ghcr.io" \
  '[ "$(dcred "$HOME/workspace/github-perso/app" | jq -r .Secret)" = ghp_PKGperso ]' \
  '[ "$(dcred "$HOME/workspace/github-perso/app" https://ghcr.io | jq -r .Username)" = jd-renomme ]' \
  '! dcred "$HOME/workspace/github-perso/app" docker.io >/dev/null'
cp "$dk.dotfiles-bak" "$dk.bak-test"
check "une sauvegarde Docker avec d'anciens identifiants est signalée, sans être supprimée" \
  '! dotfiles-generate 2>&1 | grep -q "identifiants Docker en clair"' \
  'echo "{\"auths\":{\"ancien.example\":{\"auth\":\"ZGV2OnRlc3Q=\"}}}" > "$dk.dotfiles-bak"' \
  'dotfiles-generate 2>&1 | grep -q "identifiants Docker en clair"' \
  '[ -f "$dk.dotfiles-bak" ]'
mv "$dk.bak-test" "$dk.dotfiles-bak"
printf 'ghcr.io\npartout\nautre-orga\nghcr-orga\nghp_PKGorga\nghp_PKGorga\n\n' | dotfiles account add --type ghcr >/dev/null 2>&1
check "un 2e compte valable partout : utilisé hors du dossier lié" \
  '[ "$(dcred "$HOME/workspace/github-perso/app" | jq -r .Secret)" = ghp_PKGperso ]' \
  '[ "$(dcred "$HOME/workspace/gitlab-jdupont/app" | jq -r .Secret)" = ghp_PKGorga ]' \
  '[ "$(dcred "$HOME" | jq -r .Username)" = autre-orga ]'
check "docker login ne peut pas écrire de jeton ; list ne donne que les logins" \
  '! printf "{}" | docker-credential-dotfiles store 2>/dev/null' \
  '[ "$(docker-credential-dotfiles list)" = "{\"ghcr.io\":\"jd-renomme\"}" ]'
doc="$(dotfiles doctor 2>&1)"
check "doctor vérifie read:packages et la config Docker" \
  'has "$doc" "github-perso-ghcr : jeton accepté (read:packages)"' 'has "$doc" "ghcr.io : jetons fournis par dotfiles"' \
  'printf "ghp_PERSO\nghp_PERSO\n\n" | secret set ghcr-orga >/dev/null 2>&1' \
  'dotfiles doctor 2>&1 | grep -q "ghcr-orga : jeton accepté mais sans read:packages"'
check "un dossier utilisé par un registre ne peut pas être retiré" \
  '! printf "o\n" | dotfiles account remove github-perso >/dev/null 2>&1'
printf 'o\n' | dotfiles account remove ghcr-orga >/dev/null 2>&1; printf 'o\n' | dotfiles account remove github-perso-ghcr >/dev/null 2>&1
check "sans compte ghcr, la config Docker redevient comme avant" \
  '[ "$(jq -c "[.credsStore, .credHelpers, (.auths|keys)]" "$dk")" = "[\"desktop\",null,[\"autre.example\"]]" ]' \
  '! dcred "$HOME/workspace/github-perso/app" >/dev/null'

journey "Je fournis un jeton à une commande selon le dossier (service)"
svc="$HOME/.config/zsh/generated/services.zsh"; mkdir -p "$T/bin"
printf '#!/bin/sh\necho "NPM_TOKEN=${NPM_TOKEN:-} OTHER_TOKEN=${OTHER_TOKEN:-} args=$*"\n' > "$T/bin/pnpm"; chmod +x "$T/bin/pnpm"
runsvc() { (cd "$1" && . "$svc" && PATH="$T/bin:$PATH" pnpm a b; echo "après=${NPM_TOKEN:-vide}") 2>&1; }
printf 'npm-perso\nNPM_TOKEN\nnpm, pnpm\n\nsvc_PERSO\nsvc_PERSO\n2027-05-01\n' | dotfiles account add --type service > "$T/svc-add.log" 2>&1
printf 'autre-svc\nOTHER_TOKEN\npnpm\npartout\nsvc_OTHER\nsvc_OTHER\n\n' | dotfiles account add --type service >/dev/null 2>&1
out="$(cat "$T/svc-add.log")"
check "le compte service se lie par défaut au dossier du compte git" \
  'has "$out" "NPM_TOKEN est fourni à npm, pnpm dans $HOME/workspace/github-perso\. Rouvre"' \
  'py "assert {\"name\":\"npm-perso\",\"type\":\"service\",\"link\":\"github-perso\",\"env\":\"NPM_TOKEN\",\"tools\":\"npm,pnpm\"} in d[\"data\"][\"accounts\"]"' \
  'grep -q "^npm()" "$svc" && grep -q "^pnpm()" "$svc"'
check "dans le dossier lié, la commande reçoit le jeton (et celui valable partout)" \
  'has "$(runsvc "$HOME/workspace/github-perso/app")" "NPM_TOKEN=svc_PERSO OTHER_TOKEN=svc_OTHER args=a b"'
check "ailleurs, seulement le jeton valable partout" \
  'has "$(runsvc "$HOME")" "NPM_TOKEN= OTHER_TOKEN=svc_OTHER"'
check "la variable n'existe que pendant la commande" \
  'has "$(runsvc "$HOME/workspace/github-perso/app")" "après=vide"'
check "variable invalide ou sensible (PATH…), commande réservée et dossier inconnu refusés" \
  '! printf "x\nnpm_token\nnpm\n" | dotfiles account add --type service >/dev/null 2>&1' \
  '! printf "x\nPATH\nnpm\n" | dotfiles account add --type service >/dev/null 2>&1' \
  '! printf "x\nX_TOKEN\ngit\n" | dotfiles account add --type service >/dev/null 2>&1' \
  '! printf "x\nX_TOKEN\nnpm\nbedrock\n" | dotfiles account add --type service >/dev/null 2>&1' \
  '! py "assert any(a[\"name\"]==\"x\" for a in d[\"data\"][\"accounts\"])" 2>/dev/null'
check "account list montre variable, commandes et dossier" \
  'dotfiles account list | grep -q "^  npm-perso  *service  *NPM_TOKEN → npm,pnpm (github-perso)"'
printf 'o\n' | dotfiles account remove npm-perso >/dev/null 2>&1; printf 'o\n' | dotfiles account remove autre-svc >/dev/null 2>&1
check "retirer les comptes retire les fonctions" '! grep -q "^pnpm()" "$svc"'

# En dernier : la partie s'arrête sur un Mac sans dotfiles
journey "Je désinstalle dotfiles : il ne reste que ce qui est à moi (#199)"
mkdir -p "$HOME/.dotfiles-backup/20260101-000000"; echo "# mon ancien zshrc" > "$HOME/.dotfiles-backup/20260101-000000/.zshrc"
git init -q "$HOME/workspace/github-perso/apres"
printf 'o\nn\n' | dotfiles uninstall > "$T/uninstall.log" 2>&1; rc=$?
cs="$HOME/.claude/settings.json"
check "le shell, git et les commandes de dotfiles sont retirés ; un fichier d'avant l'installation revient" \
  '[ $rc = 0 ]' '[ "$(cat "$HOME/.zshrc")" = "# mon ancien zshrc" ]' '[ ! -e "$HOME/.zshenv" ] && [ ! -e "$HOME/.gitconfig" ]' \
  '[ ! -e "$HOME/.local/bin/dotfiles" ] && [ ! -e "$HOME/.local/bin/dotfiles-git-credential" ] && [ ! -d "$HOME/.local/lib/dotfiles" ]' \
  '[ ! -d "$HOME/.config/dotfiles" ] && [ ! -d "$HOME/.config/zsh/generated" ] && [ ! -e "$HOME/.config/git/accounts.gitconfig" ]' \
  '[ -z "$(git config --global --get core.hooksPath)" ] && [ -z "$(git config --global --get-all credential.helper)" ]' \
  'git -C "$HOME/workspace/github-perso/apres" -c user.name=t -c user.email=t@t.example commit -q --allow-empty -m essai'
check "Claude Code, opencode et Docker gardent mes réglages, sans rien de dotfiles" \
  '[ "$(jq -r .theme "$cs")" = dark ] && jq -e ".permissions.allow|index(\"Bash(npm test)\")" "$cs" >/dev/null' \
  'jq -e ".permissions.deny == [\"Read(./secret.txt)\"]" "$cs" >/dev/null' \
  '! grep -q "dotfiles" "$cs" && ! grep -q "dotfiles" "$HOME/.claude.json" 2>/dev/null' \
  '[ "$(jq -c ".permissions" "$oc")" = "[{\"action\":\"shell\",\"resource\":\"npm test\",\"effect\":\"allow\"}]" ]' \
  '[ "$(jq -c ".experimental.policies" "$oc")" = "[{\"action\":\"provider.use\",\"resource\":\"openai\",\"effect\":\"deny\"}]" ]' \
  '! jq -e ".credHelpers // {} | to_entries | map(select(.value == \"dotfiles\")) | length > 0" "$HOME/.docker/config.json" >/dev/null'
check "les jetons et la config restent, pour réinstaller (sans --avec-jetons)" \
  '[ -f "$cfg" ] && grep -q "name = \"bedrock\"" "$cfg"' '[ -n "$(ls -A "$HOME/.mock-kc" 2>/dev/null)" ]' \
  'grep -q "dotfiles uninstall --avec-jetons" "$T/uninstall.log"'
echo cle > "$HOME/.ssh/dotfiles-sign-github-perso"
: > "$HOME/Library/Keychains/secrets-pro.keychain-db"; : > "$HOME/Library/Keychains/secrets-Autre App.keychain-db"
check "--avec-jetons efface les trousseaux (casquettes comprises) et les clés de signature, seulement après « supprimer »" \
  'printf "o\nn\nnon\n" | DOTFILES_LIB="$REPO/home/dot_local/lib/dotfiles" bash "$REPO/home/dot_local/bin/executable_dotfiles" uninstall --avec-jetons >/dev/null 2>&1; [ -f "$HOME/Library/Keychains/work-secrets.keychain-db" ] && [ -f "$HOME/.ssh/dotfiles-sign-github-perso" ]' \
  'printf "o\nn\nsupprimer\n" | DOTFILES_LIB="$REPO/home/dot_local/lib/dotfiles" bash "$REPO/home/dot_local/bin/executable_dotfiles" uninstall --avec-jetons >/dev/null 2>&1; [ ! -e "$HOME/Library/Keychains/work-secrets.keychain-db" ] && [ ! -e "$HOME/.ssh/dotfiles-sign-github-perso" ]' \
  '[ ! -e "$HOME/Library/Keychains/secrets-pro.keychain-db" ] && [ -e "$HOME/Library/Keychains/secrets-Autre App.keychain-db" ]'

# ═══ Gestion du Mac (catalogue, état, nettoyage) ═════════════════════════════
}
