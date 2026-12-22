# shellcheck shell=bash
# Partie « casquettes » de tests/run.sh : casquettes et trousseau par casquette.
# Chargée par run.sh, qui fournit check, journey, new_mac et les autres fonctions communes (ADR 0008).

part_casquettes() {
  new_mac; brain_mac; brain_ctx

journey "J'organise mes comptes en casquettes, un trousseau par casquette"
SECRETS="$SECRETS|toknotion_|tokjira_|tokpro_"
dotfiles module add brain --account github-perso --remote "$ctx" >/dev/null 2>&1 </dev/null
printf 'gitlab\ngitlab.entreprise.example\njdupont\ngitlab-pro\n\njd@entreprise.example\ntokpro_gl\ntokpro_gl\n\n' | dotfiles account add >/dev/null 2>&1
pro="$HOME/workspace/gitlab-pro"; perso="$HOME/workspace/github-perso"
check "module actif sans casquettes.toml : aucune casquette, rien ne change" \
  'dotfiles casquette list | grep -q "Aucune casquette"' '[ "$(secret get github-perso)" = tok-github-perso ]'
printf 'toknotion_1\ntoknotion_1\n\n' | secret set notion >/dev/null 2>&1   # avant les casquettes : work-secrets
dotfiles casquette add pro >/dev/null 2>&1; dotfiles casquette add perso >/dev/null 2>&1
ct() { python3 -c "import tomllib,sys;d=tomllib.load(open(sys.argv[1],'rb'));$1" "$repo/casquettes.toml"; }
check "casquette add : casquettes.toml écrit dans le clone, commit direct et poussé" \
  '[ "$(ct "print(\" \".join(d))")" = "pro perso" ]' \
  '[ "$(git -C "$repo" status --porcelain | wc -l)" = 0 ] && [ "$(git -C "$repo" rev-parse HEAD)" = "$(git --git-dir="$ctx" rev-parse main)" ]' \
  'git -C "$repo" log -1 --format=%s | grep -q "^casquettes : ajout de perso$"'
cj() { dotfiles casquette list --json | jq -r "$1"; }
check "autant de casquettes qu'on veut, chacune son symbole et sa couleur, écrits à la création (#236)" \
  '[ "$(ct "print(d[\"pro\"][\"symbole\"] + d[\"pro\"][\"couleur\"], d[\"perso\"][\"symbole\"] + d[\"perso\"][\"couleur\"])")" = "■bleu ●violet" ]' \
  'dotfiles casquette add mission-b >/dev/null 2>&1 && [ "$(cj ".casquettes[] | select(.name == \"mission-b\") | .symbole + .couleur")" = "▲cyan-vif" ]' \
  'dotfiles set casquette mission-b symbole ★ >/dev/null 2>&1 && [ "$(ct "print(d[\"mission-b\"][\"symbole\"] + d[\"mission-b\"][\"couleur\"])")" = "★cyan-vif" ]' \
  'dotfiles set casquette mission-b couleur laiton >/dev/null 2>&1 && [ "$(cj ".casquettes[] | select(.name == \"mission-b\") | .couleur")" = laiton ]' \
  '! dotfiles set casquette mission-b symbole ■ >/dev/null 2>&1 && ! dotfiles set casquette mission-b symbole X >/dev/null 2>&1 && ! dotfiles set casquette mission-b couleur rouge >/dev/null 2>&1' \
  '[ "$(cj ".commun_symbole + .commun_couleur")" = "◆gris" ]' \
  'dotfiles casquette remove mission-b >/dev/null 2>&1 && [ "$(ct "print(\" \".join(d))")" = "pro perso" ]'
check "noms refusés : commun, invalide, doublon" \
  '! dotfiles casquette add commun >/dev/null 2>&1' '! dotfiles casquette add "Pro!" >/dev/null 2>&1' '! dotfiles casquette add pro >/dev/null 2>&1'
dotfiles set account gitlab-pro casquette pro >/dev/null 2>&1
dotfiles set account github-perso casquette perso >/dev/null 2>&1
dotfiles set account bedrock casquette pro >/dev/null 2>&1; dotfiles set casquette pro passerelle bedrock >/dev/null 2>&1; printf "o\n" | dotfiles account remove litellm >/dev/null 2>&1
check "set account … casquette : le compte rejoint la casquette, une seule à la fois" \
  '[ "$(ct "print(\",\".join(d[\"pro\"][\"comptes\"]))")" = "gitlab-pro,bedrock" ]' \
  'dotfiles set account bedrock casquette perso >/dev/null 2>&1 && [ "$(ct "print(\",\".join(d[\"pro\"][\"comptes\"]), \",\".join(d[\"perso\"][\"comptes\"]))")" = "gitlab-pro github-perso,bedrock" ]' \
  'dotfiles set account bedrock casquette pro >/dev/null 2>&1' \
  '! dotfiles set account inconnu casquette pro >/dev/null 2>&1' '! dotfiles set account bedrock casquette nulle-part >/dev/null 2>&1'
check "set casquette … passerelle : un compte LiteLLM ou Bedrock de la casquette" \
  '! dotfiles set casquette pro passerelle github-perso >/dev/null 2>&1' \
  '! dotfiles set casquette pro passerelle gitlab-pro >/dev/null 2>&1' \
  'dotfiles set casquette pro passerelle bedrock >/dev/null 2>&1 && [ "$(ct "print(d[\"pro\"][\"passerelle\"])")" = bedrock ]'
if zsh_or_skip "casquette dans l'invite"; then
  inv() { ZCACHE="$T/zc-inv" zsh -c 'source ~/.zshrc >/dev/null 2>&1; cd "$1" && print -r -- "${DOTFILES_CASQ_BLEU:-}|${DOTFILES_CASQ_VIOLET:-}|${DOTFILES_CASQ_GRIS:-}"' _ "$1"; }
  check "l'invite montre la casquette du dossier, calculée en zsh à chaque cd ; une nouvelle apparence suit (#215)" \
    '[ "$(inv "$pro")" = "■ pro||" ] && [ "$(inv "$perso")" = "|● perso|" ] && [ "$(inv "$HOME")" = "||◆ commun" ]' \
    'dotfiles set casquette perso symbole ★ >/dev/null 2>&1 && [ "$(inv "$perso")" = "|★ perso|" ]' \
    'dotfiles set casquette perso symbole ● >/dev/null 2>&1 && grep -q "_dotfiles_casq_dirs" "$HOME/.config/zsh/generated/casquettes.zsh"'
fi
ici() { (cd "$1" && dotfiles ici --json) | jq -r "$2"; }
check "dotfiles ici : casquette et apparence, trousseau, compte git, compte IA du dossier, en lecture seule (#215)" \
  '[ "$(ici "$pro" ".casquette.name + .casquette.symbole + \" \" + .git.account + \" \" + .trousseau.name")" = "pro■ gitlab-pro secrets-pro" ]' \
  '[ "$(ici "$pro" ".ia.account")" = bedrock ] && [ "$(ici "$pro" ".git.agent_token")" = null ]' \
  '[ "$(ici "$perso" ".casquette.name + .casquette.symbole")" = "perso●" ]' \
  '[ "$(ici "$HOME" ".casquette.name + .casquette.symbole + \" \" + (.git | tostring)")" = "commun◆ null" ]' \
  '(cd "$pro" && dotfiles ici --check >/dev/null 2>&1); [ $? = 2 ]'
check "casquette list : la casquette du dossier courant ; --json pour les interfaces" \
  '[ "$(cd "$pro" && dotfiles casquette list --json | jq -r .here)" = pro ]' \
  '[ "$(cd "$perso/context" && dotfiles casquette list --json | jq -r .here)" = perso ]' \
  '[ "$(cd "$HOME" && dotfiles casquette list --json | jq -r .here)" = commun ]' \
  '(cd "$pro" && dotfiles casquette list 2>&1) | grep -q "Trousseau absent pour : pro perso commun"'
printf "https://litellm.entreprise.example\n\nsk-test-key\nsk-test-key\n2027-03-01\n" | dotfiles account add --type litellm --casquette pro >/dev/null 2>&1
dotfiles set account litellm models "claude-sonnet,gpt-x" >/dev/null 2>&1
ocbl="$HOME/.mock-opencode.log"
ocb() { : > "$ocbl"; ( cd "$1" && shift && env "$@" PATH="$REPO/tests/mock-opencode:$PATH" bash -c '. "$1"; opencode' _ "$tz" >/dev/null 2>"$HOME/.mock-opencode.err" ); }
dotfiles set account litellm casquette pro >/dev/null 2>&1
dotfiles set account bedrock casquette perso >/dev/null 2>&1; dotfiles set casquette perso passerelle bedrock >/dev/null 2>&1
check "filtre des passerelles : un compte de casquette ne sert que dans les dossiers de sa casquette" \
  '[ "$(cd "$pro" && dotfiles-gateway opencode)" = litellm ]' \
  '! (cd "$perso" && DOTFILES_GATEWAY=litellm dotfiles-gateway opencode >/dev/null 2>&1)' \
  '! (cd "$perso" && dotfiles-api-key litellm >/dev/null 2>&1)' \
  '(cd "$pro" && dotfiles-api-key litellm >/dev/null 2>&1)' \
  '! (cd "$HOME" && DOTFILES_GATEWAY=litellm dotfiles-gateway opencode >/dev/null 2>&1)'
check "résolution : compte de la casquette, DOTFILES_GATEWAY, sinon refus avec la commande à utiliser" \
  '[ "$(cd "$perso" && dotfiles-gateway claude-code)" = bedrock ]' \
  '[ "$(cd "$perso" && DOTFILES_GATEWAY=bedrock dotfiles-gateway opencode)" = bedrock ]' \
  '[ "$(cd "$HOME" && dotfiles-gateway claude-code 2>&1 | grep -c DOTFILES_GATEWAY)" = 1 ]'
check "claude() au lancement : le compte du dossier, jamais celui d'une autre casquette ; sans compte autorisé il démarre quand même" \
  'cl "$pro"; clog | grep -q -- "--settings .*dotfiles-api-key litellm" && clog | grep -q "usebedrock= "' \
  'cl "$perso"; clog | grep -q "usebedrock=1 region=eu-west-3 bedrockkey=set" && ! clog | grep -q -- "--settings"' \
  'cl "$HOME"; [ -n "$(clog)" ] && ! clog | grep -q -- "--settings\|usebedrock=1" && grep -q "sans passerelle" "$HOME/.mock-claude.err"' \
  'cl "$perso" DOTFILES_GATEWAY=litellm; [ -z "$(clog)" ] && grep -q "pas autorisé" "$HOME/.mock-claude.err"' \
  'cl "$pro" DOTFILES_GATEWAY=litellm; clog | grep -q -- "--settings .*litellm"'
dotfiles tool remove claude-code >/dev/null 2>&1
out="$(printf 'n\n\n\n' | dotfiles tool add claude-code 2>&1)"
check "tool add avec des casquettes : aucune question de passerelle, le repli est choisi seul (régression)" \
  '! has "$out" "Passerelle :"' 'has "$out" "selon la casquette du dossier"' 'dotfiles tool list | grep -q "^  claude.code"' \
  '[ "$(cd "$pro" && dotfiles-gateway claude-code)" = litellm ] && [ "$(cd "$perso" && dotfiles-gateway claude-code)" = bedrock ]'
chezmoi apply >/dev/null 2>&1
check "opencode au lancement : serveur privé, clé et configuration du compte du dossier, jamais d'une autre casquette ; sans compte autorisé il ne démarre pas" \
  'ocb "$pro"; grep -q "^run --standalone key=set sum=$(printf %s sk-test-key | cksum | cut -d" " -f1) " "$ocbl" && [ "$(sed "s/.* cfg=//" "$ocbl" | jq -r ".providers | keys | join(\",\")")" = litellm-litellm ]' \
  'ocb "$perso"; grep -q "region=eu-west-1 cfg=.*amazon-bedrock/mon-modele-v1" "$ocbl"' \
  'ocb "$HOME"; ! grep -q . "$ocbl" && grep -q "aucun compte IA autorisé" "$HOME/.mock-opencode.err"' \
  'ocb "$perso" DOTFILES_GATEWAY=litellm; ! grep -q . "$ocbl"' \
  'ocb "$pro" DOTFILES_GATEWAY=litellm; grep -q "key=set" "$ocbl"'
check "réglages globaux de Claude Code et d'opencode : aucun compte de casquette (lus aussi par l'éditeur et l'appli)" \
  '[ "$(jq -r ".apiKeyHelper // \"aucun\"" "$HOME/.claude/settings.json")" = aucun ]' \
  '[ "$(jq -r ".env.ANTHROPIC_BASE_URL // \"aucun\"" "$HOME/.claude/settings.json")" = aucun ]'  \
  '[ "$(jq -r ".providers.litellm // \"aucun\"" "$oc")" = aucun ]'
dotfiles set account litellm casquette "" >/dev/null 2>&1
dotfiles set casquette perso passerelle "" >/dev/null 2>&1
check "un compte commun sert partout, même hors dossier de casquette" \
  '[ "$(cd "$HOME" && DOTFILES_GATEWAY=litellm dotfiles-gateway opencode)" = litellm ]' \
  '(cd "$perso" && dotfiles-api-key litellm >/dev/null 2>&1)'
dotfiles set account litellm casquette pro >/dev/null 2>&1
check "models : le refus d'un compte de casquette nomme le dossier et dit où se placer ; dans un dossier de la casquette, il passe l'autorisation" \
  'out="$(cd "$perso" && dotfiles models litellm 2>&1)"; has "$out" "n.est pas autorisé ici (casquette pro, dossier perso)" && has "$out" "place-toi dans un dossier de cette casquette"' \
  '! has "$(cd "$pro" && dotfiles models litellm 2>&1)" "pas autorisé"'
dotfiles set account litellm casquette "" >/dev/null 2>&1
check "ia use : la passerelle de la casquette du dossier (compte de la casquette ou commun), jamais le compte d'une autre" \
  '(cd "$pro" && dotfiles ia use litellm >/dev/null 2>&1) && [ "$(ct "print(d[\"pro\"][\"passerelle\"])")" = litellm ]' \
  '! (cd "$pro" && dotfiles ia use bedrock >/dev/null 2>&1) && [ "$(ct "print(d[\"pro\"][\"passerelle\"])")" = litellm ]' \
  'out="$(cd "$pro" && dotfiles ia 2>&1)"; has "$out" "casquette pro" && has "$out" "● litellm" && has "$out" "bedrock .*perso .*interdit ici"' \
  '[ "$(cd "$pro" && dotfiles-gateway claude-code)" = litellm ]'
check "ia default : un compte commun seulement ; hors casquette, ia use le pose" \
  '! dotfiles ia default bedrock >/dev/null 2>&1 && [ -z "$(sed -n "s/^gateway_default = \"\(.*\)\"/\1/p" "$cfg")" ]' \
  '(cd "$HOME" && dotfiles ia use litellm >/dev/null 2>&1) && [ "$(sed -n "s/^gateway_default = \"\(.*\)\"/\1/p" "$cfg")" = litellm ]' \
  '[ "$(cd "$HOME" && dotfiles-gateway claude-code)" = litellm ] && [ "$(cd "$perso" && dotfiles-gateway opencode)" = litellm ]' \
  'dotfiles ia default "" >/dev/null 2>&1 && [ -z "$(sed -n "s/^gateway_default = \"\(.*\)\"/\1/p" "$cfg")" ]'
dotfiles set account bedrock casquette pro >/dev/null 2>&1; dotfiles set casquette pro passerelle bedrock >/dev/null 2>&1; printf "o\n" | dotfiles account remove litellm >/dev/null 2>&1
check "trousseaux pas encore créés : les jetons restent lus dans work-secrets" \
  '[ "$(cred "$pro" gitlab.entreprise.example)" = tokpro_gl ]' '[ "$(cred "$perso" github.com)" = tok-github-perso ]'
secret init >/dev/null 2>&1
out="$(dotfiles doctor 2>&1)"
check "secret init : un trousseau par casquette et un commun ; doctor signale ce qui reste à migrer" \
  'for c in pro perso commun; do [ -f "$HOME/Library/Keychains/secrets-$c.keychain-db" ] || exit 1; done' \
  'has "$out" "Casquettes" && has "$out" "Encore dans work-secrets : .*gitlab-pro.* → secret migrate"'
nq="$(secret migrate </dev/null 2>&1 | grep -o "Casquette de" | wc -l)"
answers=""; for i in $(seq "$nq"); do answers="${answers}perso\n"; done
out="$(printf "${answers}o\n" | secret migrate 2>&1)"
check "secret migrate : chaque compte dans le trousseau de sa casquette, les autres secrets à ma demande" \
  'has "$out" "gitlab-pro .*work-secrets → secrets-pro" && has "$out" "github-perso .*work-secrets → secrets-perso"' \
  'ls "$HOME/.mock-kc/secrets-pro.keychain-db" | grep -q "@@gitlab-pro$" && ! ls "$HOME/.mock-kc" | grep -q "@@gitlab-pro$"' \
  'ls "$HOME/.mock-kc/secrets-perso.keychain-db" | grep -q "@@notion$"' \
  'out="$(printf "o\n" | secret migrate 2>&1)"; has "$out" "Rien à déplacer"'
check "git trouve toujours le jeton du compte du dossier" \
  '[ "$(cred "$pro" gitlab.entreprise.example)" = tokpro_gl ]' '[ "$(cred "$perso/context" github.com)" = tok-github-perso ]'
check "un secret sans préfixe : celui de la casquette du dossier, jamais d'une autre" \
  '[ "$(cd "$perso/context" && secret get notion)" = toknotion_1 ]' \
  '! (cd "$pro" && secret get notion >/dev/null 2>&1)' '! (cd "$HOME" && secret get notion >/dev/null 2>&1)' \
  '[ "$(cd "$pro" && secret get perso/notion)" = toknotion_1 ]'
(cd "$pro" && printf 'tokjira_1\ntokjira_1\n\n' | secret set jira >/dev/null 2>&1)
check "secret set dans un dossier pro : rangé dans secrets-pro ; préfixe explicite possible" \
  'ls "$HOME/.mock-kc/secrets-pro.keychain-db" | grep -q "@@jira$"' \
  'printf "tokpro_2\ntokpro_2\n\n" | secret set pro/wiki 2>&1 | grep -q "enregistré dans secrets-pro"' \
  '! printf "x\nx\n\n" | secret set inconnue/wiki >/dev/null 2>&1'
check "dotfiles-secret-exec : préfixe ou casquette du dossier" \
  '[ "$(dotfiles-secret-exec T=perso/notion -- sh -c "printf %s \"\$T\"")" = toknotion_1 ]' \
  '[ "$(cd "$pro" && dotfiles-secret-exec T=jira:Bearer -- sh -c "printf %s \"\$T\"")" = Bearertokjira_1 ]' \
  '! (cd "$perso" && dotfiles-secret-exec T=jira -- true 2>/dev/null)'
secret lock perso >/dev/null 2>&1
check "perso verrouillé : une session pro marche, rien de perso n'est lisible" \
  '[ "$(cred "$pro" gitlab.entreprise.example)" = tokpro_gl ] && [ "$(cd "$pro" && secret get jira)" = tokjira_1 ]' \
  '[ -z "$(cred "$perso" github.com)" ] && ! secret get perso/notion >/dev/null 2>&1' \
  'out="$(cd "$perso" && secret unlock 2>&1)"; has "$out" "secrets-perso déverrouillé" && ! has "$out" "secrets-pro" && [ "$(secret get perso/notion)" = toknotion_1 ]'
printf 'github\n\nautre\ngithub-orga\n\no@orga.example\ntokpro_orga\ntokpro_orga\n\n' | dotfiles account add --casquette pro >/dev/null 2>&1
printf 'github\n\nmoi\ngithub-moi\n\nm@moi.example\nperso\ntokpro_moi\ntokpro_moi\n\n' | dotfiles account add >/dev/null 2>&1
check "account add : --casquette, ou la question ; le jeton va directement dans le bon trousseau" \
  '[ "$(ct "print(d[\"pro\"][\"comptes\"][-1], d[\"perso\"][\"comptes\"][-1])")" = "github-orga github-moi" ]' \
  'ls "$HOME/.mock-kc/secrets-pro.keychain-db" | grep -q "@@github-orga$" && ls "$HOME/.mock-kc/secrets-perso.keychain-db" | grep -q "@@github-moi$"' \
  '[ "$(cred "$HOME/workspace/github-orga" github.com)" = tokpro_orga ]'
out="$(dotfiles set account github-moi casquette "" 2>&1)"
check "un compte rendu à commun : retiré du fichier, jeton à ranger par secret migrate" \
  '[ "$(ct "print(\"github-moi\" in d[\"perso\"][\"comptes\"])")" = False ] && has "$out" "secret migrate"' \
  'out="$(printf "o\n" | secret migrate 2>&1)"; has "$out" "github-moi .*secrets-perso → secrets-commun"' \
  '[ "$(cred "$HOME/workspace/github-moi" github.com)" = tokpro_moi ]'
# Sur une autre machine : modification à la main, avec commentaires
git -C "$seed" pull -q "$ctx" main
python3 - "$seed/casquettes.toml" <<'PY'
import sys; p = sys.argv[1]; s = open(p).read()
s = s.replace('[perso]\n', '# Mes projets à moi\n[perso]   # rôle perso\n').replace('connecteurs = []\n', 'connecteurs = ["notion"]   # garder\n', 1)
s += '\n[asso]\ncomptes = [\n  "gitlab-pro",\n  "hors-de-ce-mac",\n]\n'
open(p, 'w').write(s)
PY
git -C "$seed" -c user.name=t -c user.email=t@t.example commit -qam "à la main" && git -C "$seed" push -q "$ctx" main
dotfiles brain sync >/dev/null 2>&1
out="$(dotfiles doctor 2>&1)"
check "doctor : compte absent de ce Mac, compte cité par deux casquettes" \
  'has "$out" "asso cite le compte « hors-de-ce-mac », absent de ce Mac"' \
  'has "$out" "« gitlab-pro » est cité par plusieurs casquettes : pro, asso"' \
  'has "$out" "Trousseau secrets-asso absent"'
check "un compte absent de ce Mac peut être rendu à commun, pas rattaché ailleurs" \
  'dotfiles set account hors-de-ce-mac casquette "" >/dev/null 2>&1 && ! grep -q hors-de-ce-mac "$repo/casquettes.toml"' \
  '! dotfiles set account hors-de-ce-mac casquette pro >/dev/null 2>&1'
check "casquette remove refuse une casquette qui porte encore des comptes : ils passeraient à commun (régression)" \
  'o="$(dotfiles casquette remove asso 2>&1)"; [ $? != 0 ] && has "$o" "casquette quitter asso"' 'grep -q "^\[asso\]" "$repo/casquettes.toml"'
dotfiles set account gitlab-pro casquette pro >/dev/null 2>&1
dotfiles casquette remove asso >/dev/null 2>&1; dotfiles set casquette pro passerelle "" >/dev/null 2>&1
check "les commandes gardent ce qui a été écrit à la main ; casquette remove" \
  'grep -q "^# Mes projets à moi$" "$repo/casquettes.toml" && grep -q "^\[perso\]   # rôle perso$" "$repo/casquettes.toml"' \
  'grep -q "^connecteurs = \[\"notion\"\]   # garder$" "$repo/casquettes.toml" && ! grep -q "asso\|^passerelle" "$repo/casquettes.toml"' \
  '[ "$(ct "print(\" \".join(d))")" = "pro perso" ]' \
  '[ "$(git --git-dir="$ctx" log -1 --format=%s main)" = "casquettes : passerelle de pro : aucune" ]'
mv "$ctx" "$ctx.off"
out="$(dotfiles casquette add hors-ligne 2>&1)"; mv "$ctx.off" "$ctx"
check "hors ligne : la modification est commitée, puis poussée par brain sync" \
  'has "$out" "pas encore poussé" && grep -q "^\[hors-ligne\]" "$repo/casquettes.toml"' \
  'dotfiles brain sync >/dev/null 2>&1 && [ "$(git -C "$repo" rev-parse HEAD)" = "$(git --git-dir="$ctx" rev-parse main)" ]'
dotfiles casquette remove hors-ligne >/dev/null 2>&1

journey "Les connecteurs viennent du dépôt de contexte, filtrés par casquette"
SECRETS="$SECRETS|tokgl_"
cj="$HOME/.claude.json"; mcpd="$HOME/.config/dotfiles/mcp"
git -C "$seed" pull -q "$ctx" main; mkdir -p "$seed/acces"
cat > "$seed/acces/connecteurs.toml" <<'EOT'
[[mcp]]
name = "gitlab"
command = ["npx", "-y", "gitlab-mcp"]
casquette = "pro"
portee = "local"
vars = { GITLAB_URL = "https://gitlab.entreprise.example" }
secrets = { GITLAB_TOKEN = "mcp-pro-gitlab" }

[[mcp]]
name = "wiki"
url = "https://wiki.example.com/mcp"
casquette = "perso"
portee = "distant"

[[mcp]]
name = "notion"
url = "https://mcp.notion.example/mcp"
casquette = "perso"
portee = "compte"

[[mcp]]
name = "outil"            # même nom qu'un serveur local : le dépôt de contexte l'emporte
url = "https://commun.example/mcp"

[[mcp]]
name = "mauvais"
command = ["x"]
casquette = "pro"
secrets = { T = "mcp-autre-nom" }
EOT
git -C "$seed" add -A && git -C "$seed" -c user.name=t -c user.email=t@t.example commit -qm "connecteurs" && git -C "$seed" push -q "$ctx" main
out="$(dotfiles brain sync 2>&1)"
check "brain sync : les connecteurs changent, les configs sont régénérées" \
  'has "$out" "Connecteurs ou casquettes modifiés"' \
  '[ "$(jq -r ".mcpServers.outil.url" "$cj")" = https://commun.example/mcp ]'
check "casquette commun : dans la config globale ; les autres, jamais" \
  '[ "$(jq -r ".mcpServers | has(\"gitlab\") or has(\"wiki\") or has(\"notion\") or has(\"mauvais\")" "$cj")" = false ]' \
  '[ "$(jq -r ".mcp.servers | has(\"gitlab\") or has(\"wiki\")" "$ocj")" = false ]'
check "Claude Code : un fichier par casquette, lanceur à jeton, aucun jeton écrit" \
  '[ "$(jq -c ".mcpServers.gitlab.args" "$mcpd/claude-pro.json")" = "[\"GITLAB_TOKEN=mcp-pro-gitlab\",\"--\",\"npx\",\"-y\",\"gitlab-mcp\"]" ]' \
  '[ "$(jq -r ".mcpServers.gitlab.command, .mcpServers.gitlab.env.GITLAB_URL" "$mcpd/claude-pro.json" | paste -sd,)" = "$HOME/.local/bin/dotfiles-secret-exec,https://gitlab.entreprise.example" ]' \
  '[ "$(jq -r ".mcpServers | keys | join(\",\")" "$mcpd/claude-perso.json")" = wiki ]' \
  '[ "$(jq -r ".mcpServers.wiki.type" "$mcpd/claude-perso.json")" = http ]'
check "portée compte : seulement déclarée ; connecteur au secret mal nommé : refusé" \
  '! grep -q notion "$mcpd/claude-perso.json" && ! grep -q mauvais "$mcpd"/*.json "$pro/opencode.json"'
check "opencode : un opencode.json à la racine du dossier de chaque compte de la casquette" \
  '[ "$(jq -r ".mcp.servers.gitlab.type, .mcp.servers.gitlab.command[1]" "$pro/opencode.json" | paste -sd,)" = local,GITLAB_TOKEN=mcp-pro-gitlab ]' \
  '[ -f "$HOME/workspace/github-orga/opencode.json" ]' \
  '[ "$(jq -r ".mcp.servers | keys | join(\",\")" "$perso/opencode.json")" = wiki ]'
check "le dossier courant choisit le fichier : pro, perso, rien ailleurs ; claude() le passe à --mcp-config" \
  '[ "$(cd "$pro/projet" 2>/dev/null || cd "$pro"; dotfiles-mcp-config)" = "$mcpd/claude-pro.json" ]' \
  '[ "$(cd "$perso" && dotfiles-mcp-config)" = "$mcpd/claude-perso.json" ]' \
  '[ -z "$(cd "$HOME" && dotfiles-mcp-config)" ]' \
  'cl "$pro"; clog | grep -q -- "--mcp-config .*claude-pro.json"' 'cl "$HOME"; ! clog | grep -q -- "--mcp-config"'
out="$(dotfiles doctor 2>&1)"
check "doctor : secret manquant, connecteur refusé, connecteur à brancher dans l'appli" \
  'has "$out" "Connecteurs partagés"' \
  'has "$out" "gitlab : secret mcp-pro-gitlab absent de ce Mac → secret set mcp-pro-gitlab"' \
  'has "$out" "mauvais : refusé"' 'has "$out" "notion (perso) : à connecter dans l.appli"'
printf 'tokgl_1\ntokgl_1\n\n' | secret set mcp-pro-gitlab >/dev/null 2>&1
check "le secret mcp-<casquette>-<connecteur> va dans le trousseau de la casquette" \
  'ls "$HOME/.mock-kc/secrets-pro.keychain-db" | grep -q "@@mcp-pro-gitlab$"' \
  '[ "$(dotfiles-secret-exec T=mcp-pro-gitlab -- sh -c "printf %s \"\$T\"")" = tokgl_1 ]' \
  'out="$(dotfiles doctor 2>&1)"; has "$out" "gitlab : secret mcp-pro-gitlab" && ! has "$out" "mcp-pro-gitlab absent"'
printf '{"mcp":{"servers":{"a-moi":{"type":"remote","url":"https://moi.example/mcp"}}}}\n' > "$HOME/workspace/github-orga/opencode.json"
dotfiles regen >/dev/null 2>&1
check "un opencode.json écrit à la main n'est jamais écrasé" \
  '[ "$(jq -r ".mcp.servers | keys | join(\",\")" "$HOME/workspace/github-orga/opencode.json")" = a-moi ]'
python3 - "$seed/acces/connecteurs.toml" <<'PY2'
import sys,re; p=sys.argv[1]; s=open(p).read()
s=re.sub(r'\[\[mcp\]\]\nname = "wiki".*?\n\n','',s,flags=re.S); open(p,'w').write(s)
PY2
git -C "$seed" -c user.name=t -c user.email=t@t.example commit -qam "sans wiki" && git -C "$seed" push -q "$ctx" main
dotfiles brain sync >/dev/null 2>&1
check "connecteur retiré du dépôt : fichiers de casquette et opencode.json posés par dotfiles retirés" \
  '[ ! -e "$mcpd/claude-perso.json" ] && [ ! -e "$perso/opencode.json" ]' \
  '[ -f "$mcpd/claude-pro.json" ] && [ -f "$pro/opencode.json" ]'
rm -f "$seed/acces/connecteurs.toml"
git -C "$seed" add -A && git -C "$seed" -c user.name=t -c user.email=t@t.example commit -qm "plus de connecteurs" && git -C "$seed" push -q "$ctx" main
dotfiles brain sync >/dev/null 2>&1
check "plus de connecteurs partagés : le serveur local revient, plus aucun fichier de casquette" \
  '[ "$(jq -r ".mcpServers.outil.command" "$cj")" = "$HOME/.local/bin/dotfiles-secret-exec" ] || [ "$(jq -r ".mcpServers.outil.command" "$cj")" != null ]' \
  '[ -z "$(ls "$mcpd" 2>/dev/null)" ] && [ ! -e "$pro/opencode.json" ]' \
  '[ "$(jq -r ".mcp.servers | keys | join(\",\")" "$HOME/workspace/github-orga/opencode.json")" = a-moi ]'

journey "La barre des menus et status montrent le brain (synchro, propositions, trousseaux)"
S="$(dotfiles status --json)"
check "status --json : l'état du brain (synchro, propositions) et de chaque trousseau de casquette, avec les secrets manquants" \
  '[ "$(js ".brain.enabled")" = true ] && [ "$(js ".brain.sync.conflicts")" = 0 ] && [ "$(js ".brain.proposals.inbox")" = 0 ]' \
  '[ "$(js "[.brain.casquettes[].name]|join(\",\")")" = "pro,perso,commun" ] && [ "$(js "[.brain.casquettes[].present]|all")" = true ]' \
  '[ "$(js "[.brain.casquettes[]|select(.name==\"commun\")|.missing_secrets[]]|index(\"notion\") != null")" = true ]'
out="$(dotfiles status 2>&1)"
check "status : rubrique Brain, secrets à enregistrer, niveau « à regarder »" \
  'has "$out" "Brain"' 'has "$out" "commun : .*notion.* à enregistrer"' 'has "$out" "secret set "' '[ "$(js .level)" = warn ]'
# Entrée posée à la main dans Trousseaux d'accès : bon service, autre compte (le compte « login »)
mkdir -p "$HOME/.mock-kc/secrets-commun.keychain-db"; echo x > "$HOME/.mock-kc/secrets-commun.keychain-db/dotfiles_notion@@login"
S="$(dotfiles status --json)"
check "un secret posé à la main (bon service, autre compte) n'est pas réclamé comme manquant" \
  '[ "$(js "[.brain.casquettes[]|select(.name==\"commun\")|.missing_secrets[]]|index(\"notion\") == null")" = true ]'
rm -f "$HOME/.mock-kc/secrets-commun.keychain-db/dotfiles_notion@@login"
S="$(dotfiles status --json)"; ncas="$(js ".brain.casquettes|length")"
: > "$HOME/.mock-kc/.argv"; DOTFILES_BACKGROUND=1 dotfiles menubar refresh >/dev/null 2>&1; S="$(cat "$HOME/.local/state/dotfiles/status.json")"
check "en arrière-plan, le trousseau n'est pas sondé : l'état des casquettes du dernier calcul est gardé" \
  '! grep -q "find-generic-password" "$HOME/.mock-kc/.argv"' '[ "$(js ".brain.casquettes|length")" = "$ncas" ]' '[ "$ncas" -ge 3 ]'
out="$(menu)"
check "menu : secrets manquants par casquette, déverrouiller une casquette, mettre à jour dotfiles" \
  'has "$out" "^Brain "' 'has "$out" "secrets manquants"' 'has "$out" "Déverrouiller pro .*param1=unlock param2=pro .*terminal=true"' \
  'has "$out" "Déverrouiller perso .*param2=perso"' 'has "$out" "Mettre à jour dotfiles .*param1=update"' 'has "$out" "param1=set param2=notion"' \
  '[ "$(dotfiles status --json | jq -r ".brain.casquettes | map(.symbole + .name) | join(\",\")")" = "■pro,●perso,◆commun" ]' 'has "$out" "^--■ pro : "'
repo="$(dotfiles brain status --json | jq -r .repo)"; mkdir -p "$repo/inbox"; echo "# note" > "$repo/inbox/idee.md"
S="$(dotfiles status --json)"; out="$(menu)"
check "une note dans inbox/ est une proposition à relire" \
  '[ "$(js ".brain.proposals.inbox")" = 1 ]' 'has "$out" "1 proposition de la revue à relire"' 'has "$(dotfiles status 2>&1)" "1 proposition"'
rm -f "$repo/inbox/idee.md"
jq '.brain.sync.conflicts = 2 | .brain.sync.behind = 3 | .brain.remote = "https://github.example/moi/contexte.git" | .brain.proposals.branches = 1 | .level = "warn"' "$HOME/.local/state/dotfiles/status.json" > "$T/s.json"
cp "$HOME/.local/state/dotfiles/status.json" "$T/status.avant-brain"; cp "$T/s.json" "$HOME/.local/state/dotfiles/status.json"
out="$(bash "$HOME/.config/dotfiles/swiftbar/dotfiles.5m.sh")"; txt="$(status_render_cache=1; dotfiles status --cached --max-age 999 2>&1)"
check "conflits, retard de synchro et branche de revue : signalés dans le menu et dans status, avec le lien des pull requests" \
  'has "$out" "2 fichiers en conflit"' 'has "$out" "3 commits à récupérer .*param1=brain param2=sync"' 'has "$out" "href=https://github.example/moi/contexte/pulls"' \
  'has "$txt" "2 fichiers en conflit"' 'has "$txt" "3 commits à récupérer"' '[ "$(printf "%s\n" "$out" | head -1 | cut -d" " -f1)" -ge 2 ]'
cp "$T/status.avant-brain" "$HOME/.local/state/dotfiles/status.json"

journey "Je quitte une casquette (départ d'une entreprise) : rien ne passe à commun"
dotfiles casquette add mission >/dev/null 2>&1; secret init >/dev/null 2>&1 </dev/null
printf 'gitlab\ngitlab.mission.example\njdm\ngitlab-mission\n\njd@mission.example\nglpat-AAA\nglpat-AAA\n\n' | dotfiles account add --casquette mission >/dev/null 2>&1
mission="$HOME/workspace/gitlab-mission"; mkdir -p "$mission" "$HOME/.ssh"
echo cle > "$HOME/.ssh/dotfiles-sign-gitlab-mission"; echo pub > "$HOME/.ssh/dotfiles-sign-gitlab-mission.pub"
mkdir -p "$repo/memoire/mission" "$repo/mission/journal"
printf -- '---\ncasquette: mission\n---\nFait de mission.\n' > "$repo/memoire/mission/fait.md"; echo "- entrée" > "$repo/mission/journal/2026-12.md"
git -C "$repo" add -A memoire mission && git -C "$repo" -c user.name=t -c user.email=t@t.example commit -qm "contenu mission" && git -C "$repo" push -q
check "avant : le compte est dans la casquette, son jeton dans son trousseau" \
  '[ "$(ct "print(\",\".join(d[\"mission\"][\"comptes\"]))")" = gitlab-mission ]' '[ -e "$HOME/Library/Keychains/secrets-mission.keychain-db" ]' \
  '[ "$(secret get mission/gitlab-mission 2>/dev/null)" = glpat-AAA ]'
check "casquette quitter : un refus au départ ne change rien" \
  'printf "n\n" | dotfiles casquette quitter mission >/dev/null 2>&1; grep -q "gitlab-mission" "$cfg" && grep -q "^\[mission\]" "$repo/casquettes.toml"'
: > "$HOME/.mock-curl.log"
out="$(printf 'o\no\no\nn\no\no\na\no\n' | dotfiles casquette quitter mission 2>&1)"
check "casquette quitter : jeton révoqué par l'API GitLab, compte, jeton et clé de signature retirés, dossier gardé sur ma demande" \
  'grep -q "^DELETE https://gitlab.mission.example/api/v4/personal_access_tokens/self glpat-" "$HOME/.mock-curl.log"' 'has "$out" "Jeton révoqué chez gitlab.mission.example"' \
  '! grep -q "gitlab-mission" "$cfg"' '[ ! -f "$HOME/.ssh/dotfiles-sign-gitlab-mission" ] && [ ! -f "$HOME/.ssh/dotfiles-sign-gitlab-mission.pub" ]' \
  '[ -d "$mission" ]'
check "le compte n'est jamais passé par commun ; le trousseau de la casquette est supprimé" \
  'has "$out" "comptes : gitlab-mission (révocation"' '! git -C "$repo" log --format=%s -- casquettes.toml | grep -q "gitlab-mission → commun"' \
  '[ "$(git -C "$repo" log --format=%s -- casquettes.toml | grep -n "mission" | head -2 | cut -d: -f2- | paste -sd"|" -)" = "casquettes : retrait de mission|casquettes : mission : gitlab-mission retiré (casquette quittée)" ]' \
  'git -C "$repo" log --format=%s -- casquettes.toml | grep -q "mission : gitlab-mission retiré (casquette quittée)"' \
  '[ ! -e "$HOME/Library/Keychains/secrets-mission.keychain-db" ]' '[ ! -d "$HOME/.mock-kc/secrets-mission.keychain-db" ]'
check "contenu du dépôt de contexte archivé en un commit poussé ; la casquette retirée" \
  '[ -f "$repo/archives/memoire/mission/fait.md" ] && [ -f "$repo/archives/vault/mission/journal/2026-12.md" ] && [ ! -d "$repo/memoire/mission" ] && [ ! -d "$repo/mission" ]' \
  'git -C "$repo" log --format=%s | grep -q "^casquette mission quittée : contenu archivé$"' \
  '! grep -q "^\[mission\]" "$repo/casquettes.toml"' '[ "$(git -C "$repo" rev-parse HEAD)" = "$(git --git-dir="$ctx" rev-parse main)" ]'
printf '\n[mission2]\ncomptes = ["sur-un-autre-mac"]\n' >> "$repo/casquettes.toml"; git -C "$repo" -c user.name=t -c user.email=t@t.example commit -qam "mission2" && git -C "$repo" push -q
out="$(printf 'o\n' | dotfiles casquette quitter mission2 2>&1)"
check "un compte de la casquette sur un autre Mac : la casquette reste déclarée, à quitter là-bas aussi" \
  'has "$out" "Elle reste déclarée"' 'has "$out" "sur-un-autre-mac"' 'grep -q "^\[mission2\]" "$repo/casquettes.toml"'
python3 - "$repo/casquettes.toml" <<'PY'
import sys; p = sys.argv[1]; s = open(p).read(); open(p, "w").write(s.replace('\n[mission2]\ncomptes = ["sur-un-autre-mac"]\n', ""))
PY
git -C "$repo" -c user.name=t -c user.email=t@t.example commit -qam "sans mission2" && git -C "$repo" push -q

journey "Je retire le module brain : les jetons reviennent dans un seul trousseau"
out="$(dotfiles module remove brain 2>&1 </dev/null)"
check "le retrait prévient : sans le module, seul work-secrets est lu" \
  'has "$out" "secret migrate --back"' '[ -z "$(cred "$pro" gitlab.entreprise.example)" ]'
out="$(printf "o\n" | secret migrate --back 2>&1)"
check "secret migrate --back : tout revient dans work-secrets, git retrouve ses jetons" \
  'has "$out" "gitlab-pro .*secrets-pro → work-secrets"' \
  '[ "$(cred "$pro" gitlab.entreprise.example)" = tokpro_gl ] && [ "$(cred "$perso" github.com)" = tok-github-perso ]' \
  '[ "$(secret get notion)" = toknotion_1 ] && [ "$(secret get jira)" = tokjira_1 ]'

S="$(dotfiles status --json)"
check "sans le module brain : ni rubrique ni menu Brain" '[ "$(js ".brain")" = null ]' '! has "$(dotfiles status 2>&1)" "Brain"' '! has "$(menu)" "^Brain "'
}
