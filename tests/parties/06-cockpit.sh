# shellcheck shell=bash
# Partie « cockpit » de tests/run.sh : serveur du cockpit (API).
# Chargée par run.sh, qui fournit check, journey, new_mac et les autres fonctions communes (ADR 0008).

part_cockpit() {
  new_mac; brain_mac; brain_ctx
  dotfiles module add brain --account github-perso --remote "$ctx" >/dev/null 2>&1 </dev/null

journey "J'ouvre le cockpit : serveur local protégé, clone propre, jeton par lancement (ADR 0005)"
# Le vrai curl (le faux, de tests/mock, ne parle qu'à l'API des jetons) ; le code HTTP est renvoyé, le corps va dans $T/ck.body
rcurl() { PATH=/usr/local/bin:/usr/bin:/bin curl "$@"; }
ck() { rcurl -s -o "$T/ck.body" -w '%{http_code}' "$@"; }
ck_start() {  # lance le cockpit en arrière-plan : CK_PID, CK_PORT, CK_TOK
  : > "$T/cockpit.log"; local i=0
  dotfiles cockpit --no-open "$@" >"$T/cockpit.log" 2>&1 </dev/null &
  CK_PID=$!
  while [ $i -lt 60 ] && ! grep -q 'Cockpit prêt' "$T/cockpit.log" && kill -0 $CK_PID 2>/dev/null; do sleep 0.2; i=$((i + 1)); done
  CK_URL="$(sed -n 's/^Cockpit prêt : //p' "$T/cockpit.log")"
  CK_PORT="$(printf '%s' "$CK_URL" | sed -n 's|^http://127.0.0.1:\([0-9]*\)/.*|\1|p')"; CK_TOK="${CK_URL##*#token=}"; CK_TOK="${CK_TOK%%&*}"; CK_API="http://127.0.0.1:$CK_PORT/api/v1"
}
ck_stop() { kill $CK_PID 2>/dev/null; wait $CK_PID 2>/dev/null; CK_RC=$?; }
cclone="$HOME/.local/state/dotfiles/cockpit/context"; cui="$HOME/.local/share/dotfiles/cockpit/ui"
ckpt="$T/cockpit-ui-src"; cp -R "$REPO/cockpit/ui" "$ckpt"; rm -rf "$ckpt/node_modules" "$ckpt/dist" "$ckpt/package-lock.json"
export DOTFILES_COCKPIT_SRC="$ckpt"   # les sources de l'interface (et un faux fichier verrou), sans toucher au dépôt

check "sans le module cockpit : refusé, et module list le dit" \
  'dotfiles module list | grep -q "cockpit : inactif"' \
  '! dotfiles cockpit --no-open >/dev/null 2>&1' \
  'has "$(dotfiles cockpit 2>&1)" "dotfiles module add cockpit"'
out="$(dotfiles module add cockpit 2>&1 </dev/null)"; rc=$?
check "module add cockpit sans fichier verrou : refusé, rien d'activé" \
  '[ $rc != 0 ] && has "$out" "package-lock.json"' '! grep -q "^cockpit = true" "$cfg"' '[ ! -e "$cui" ]'
echo '{}' > "$ckpt/package-lock.json"
out="$(dotfiles module add cockpit 2>&1 </dev/null)"; rc=$?
check "module add cockpit : interface compilée hors du dépôt (npm ci --ignore-scripts), module actif" \
  '[ $rc = 0 ]' 'grep -q "^cockpit = true" "$cfg" && dotfiles module list | grep -q "cockpit : actif"' \
  '[ -s "$cui/app.js" ] && [ -f "$cui/index.html" ] && [ -f "$cui/app.css" ]' \
  '[ -f "$cui/fonts/fraunces-latin-wght-normal.woff2" ] && [ -f "$cui/fonts/jetbrains-mono-latin-500-normal.woff2" ] && [ ! -e "$cui/fonts/LICENSE-fraunces.txt" ]' \
  'grep -q -- "--ignore-scripts" "$HOME/.mock-npm-ci.log"' '[ ! -d "$ckpt/node_modules" ] && [ ! -d "$ckpt/dist" ]'
check "doctor affiche l'état du module" 'dotfiles doctor 2>&1 | grep -q "Module cockpit"'
# Interface périmée : recompilée par refresh (donc par update) ; à jour : pas retouchée ; sans npm : gardée, avec un avertissement
echo "000périmée" > "$cui/.source"; : > "$HOME/.mock-npm-ci.log"
out="$(dotfiles module refresh 2>&1 </dev/null)"; rc=$?; built=0; [ -s "$HOME/.mock-npm-ci.log" ] && built=1
: > "$HOME/.mock-npm-ci.log"; out2="$(dotfiles module refresh 2>&1 </dev/null)"
echo "000périmée" > "$cui/.source"; cp "$cui/app.js" "$T/app.js.avant"
PATH="$T/sysbin:/usr/bin:/bin" "$HOME/.local/bin/dotfiles" module refresh >"$T/refresh.out" 2>&1 </dev/null; rc3=$?
check "refresh : interface recompilée si ses sources ont changé, laissée si à jour, gardée (avec avertissement) sans npm" \
  '[ $rc = 0 ] && [ $built = 1 ] && has "$out" "interface recompilée" && [ -s "$cui/app.js" ]' \
  '[ ! -s "$HOME/.mock-npm-ci.log" ] && ! has "$out2" "recompil"' \
  '[ $rc3 = 0 ] && grep -q "pas recompilée" "$T/refresh.out" && cmp -s "$cui/app.js" "$T/app.js.avant"'
dotfiles module refresh >/dev/null 2>&1 </dev/null

ck_start --port 0
TOK1="$CK_TOK"
check "dotfiles cockpit : adresse avec un jeton propre au lancement, clone propre créé, jeton jamais écrit sur disque" \
  '[ -n "$CK_PORT" ] && [ "${#CK_TOK}" -ge 32 ]' \
  '[ -f "$cclone/AGENTS.md" ] && [ "$(cd "$cclone" && pwd -P)" != "$(cd "$repo" && pwd -P)" ]' \
  '! grep -rqF -- "$CK_TOK" "$HOME"'
check "écoute sur 127.0.0.1 seulement" \
  '[ ! -r /proc/net/tcp ] || [ "$(awk -v p="$(printf "%04X" "$CK_PORT")" "\$4 == \"0A\" && toupper(\$2) ~ \":\" p \"\$\" { print substr(\$2, 1, 8) }" /proc/net/tcp)" = 0100007F ]' \
  '[ ! -r /proc/net/tcp6 ] || ! awk -v p="$(printf "%04X" "$CK_PORT")" "\$4 == \"0A\" && toupper(\$2) ~ \":\" p \"\$\" { f = 1 } END { exit !f }" /proc/net/tcp6'
A="Authorization: Bearer $CK_TOK"
check "Host : un autre nom est refusé (DNS rebinding), même avec le bon jeton, même pour la page" \
  '[ "$(ck -H "Host: evil.example" -H "$A" "$CK_API/status")" = 403 ]' \
  '[ "$(ck -H "Host: 127.0.0.1.evil.example:$CK_PORT" -H "$A" "$CK_API/status")" = 403 ]' \
  '[ "$(ck -H "Host: evil.example" "http://127.0.0.1:$CK_PORT/")" = 403 ]' \
  '[ "$(ck -H "Host: localhost:$CK_PORT" -H "$A" "$CK_API/status")" = 200 ]'
check "Origin : une autre origine est refusée, une écriture sans Origin aussi" \
  '[ "$(ck -H "Origin: https://evil.example" -H "$A" "$CK_API/status")" = 403 ]' \
  '[ "$(ck -H "Origin: null" -H "$A" "$CK_API/status")" = 403 ]' \
  '[ "$(ck -H "Origin: http://localhost:$((CK_PORT + 1))" -H "$A" "$CK_API/status")" = 403 ]' \
  '[ "$(ck -X POST -H "$A" "$CK_API/refresh")" = 403 ]' \
  '[ "$(ck -X POST -H "Origin: https://evil.example" -H "$A" "$CK_API/refresh")" = 403 ]' \
  '[ "$(ck -H "Origin: http://127.0.0.1:$CK_PORT" -H "$A" "$CK_API/status")" = 200 ]'
check "jeton exigé sur l'API : absent, faux, dans l'URL ou mal présenté → 401" \
  '[ "$(ck "$CK_API/status")" = 401 ]' \
  '[ "$(ck -H "Authorization: Bearer ${CK_TOK}x" "$CK_API/status")" = 401 ]' \
  '[ "$(ck "$CK_API/status?token=$CK_TOK")" = 401 ]' \
  '[ "$(ck -H "Authorization: Basic $CK_TOK" "$CK_API/status")" = 401 ]' \
  '[ "$(ck -H "$A" "$CK_API/inconnue")" = 404 ]'
rcurl -s -D "$T/ck.head" -o "$T/ck.body" "http://127.0.0.1:$CK_PORT/"
check "page d'accueil : CSP stricte, pas de CORS, rien d'incrustable ; une requête de pré-vérification est refusée" \
  'grep -qi "^content-security-policy: default-src .none.; script-src .self.; style-src .self." "$T/ck.head"' \
  'grep -qi "^x-content-type-options: nosniff" "$T/ck.head" && grep -qi "frame-ancestors .none." "$T/ck.head"' \
  '! grep -qi "^access-control-" "$T/ck.head" && grep -q "id=\"app\"" "$T/ck.body"' \
  'cp="$(ck -X OPTIONS -D "$T/ck.pre" -H "Origin: https://evil.example" -H "Access-Control-Request-Method: GET" "$CK_API/status")"; [ "$cp" -ge 400 ] && ! grep -qi "^access-control-" "$T/ck.pre"' \
  '[ "$(ck "http://127.0.0.1:$CK_PORT/../../etc/passwd")" -ge 400 ] && [ "$(ck "http://127.0.0.1:$CK_PORT/app.js")" = 200 ]'
check "polices embarquées (ADR 0010) : servies en woff2 par le cockpit, la CSP n'ouvre que font-src 'self', une police inconnue est refusée" \
  'grep -qi "^content-security-policy:.*font-src .self." "$T/ck.head"' \
  '! grep -i "^content-security-policy:" "$T/ck.head" | grep -Eqi "font-src [^;]*(https?:|data:|[*])"' \
  '[ "$(rcurl -s -o /dev/null -w "%{http_code} %{content_type}" "http://127.0.0.1:$CK_PORT/fonts/fraunces-latin-wght-normal.woff2")" = "200 font/woff2" ]' \
  '[ "$(ck "http://127.0.0.1:$CK_PORT/fonts/inconnue.woff2")" = 404 ] && [ "$(ck "http://127.0.0.1:$CK_PORT/fonts/LICENSE-fraunces.txt")" = 404 ]'
check "l'interface ne construit jamais de HTML (contenu du dépôt non fiable) et n'a ni script ni style en ligne" \
  '! grep -rEq "innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function" "$REPO/cockpit/ui/src"' \
  '! grep -Eqi "<script[^>]*>[^<]|<style|style=|onclick=|onload=" "$REPO/cockpit/ui/static/index.html"'
code="$(ck -H "$A" "$CK_API/status")"; head1="$(jq -r .repo.head "$T/ck.body")"
check "GET /api/v1/status : dépôt cloné, synchronisé, contenu lu par la bibliothèque partagée, aucune adresse ni identifiant" \
  '[ "$code" = 200 ]' \
  '[ "$(jq -r ".api, .repo.cloned, .repo.branch, .sync.ok" "$T/ck.body" | paste -sd" " -)" = "v1 true main true" ]' \
  'jq -e ".content.casquettes | type == \"array\"" "$T/ck.body" >/dev/null && jq -e ".content.facts >= 0" "$T/ck.body" >/dev/null' \
  '! grep -qF "$ctx" "$T/ck.body" && ! grep -qF -- "$CK_TOK" "$T/ck.body"'
newc="$T/ck-seed"; git clone -q "$ctx" "$newc" 2>/dev/null; echo "ok" > "$newc/cockpit-test.txt"
git -C "$newc" add -A && git -C "$newc" -c user.name=t -c user.email=t@t.example commit -qm "cockpit test" && git -C "$newc" push -q origin HEAD 2>/dev/null
code="$(ck -X POST -H "Origin: http://127.0.0.1:$CK_PORT" -H "$A" "$CK_API/refresh")"; head2="$(jq -r .repo.head "$T/ck.body")"
check "POST /api/v1/refresh : le clone avance avec le dépôt, sans rien écraser" \
  '[ "$code" = 200 ] && [ "$head2" != "$head1" ]' \
  '[ "$(printf "%s" "$head2" | cut -c1-7)" = "$(git --git-dir="$ctx" rev-parse HEAD | cut -c1-7)" ]' \
  '[ -f "$cclone/cockpit-test.txt" ] && [ "$(git -C "$cclone" status --porcelain | wc -l | tr -d " ")" = 0 ]'
out="$(dotfiles cockpit --no-open --port "$CK_PORT" 2>&1 </dev/null)"; rc=$?
check "port occupé : refus expliqué, le premier serveur continue" \
  '[ $rc != 0 ] && has "$out" "occupé"' '[ "$(ck -H "$A" "$CK_API/status")" = 200 ]'
ck_stop
check "arrêt propre (signal) : le port est libéré" \
  '[ "$CK_RC" = 0 ] && has "$(cat "$T/cockpit.log")" "Cockpit arrêté"' '! rcurl -s -o /dev/null --max-time 2 "http://127.0.0.1:$CK_PORT/"'
ck_start --port 0 relire
check "chaque lancement a son jeton : celui d'avant ne vaut plus rien ; « dotfiles cockpit relire » ouvre cet écran" \
  '[ -n "$CK_TOK" ] && [ "$CK_TOK" != "$TOK1" ]' 'case "$CK_URL" in *"#token=$CK_TOK&ecran=relire") ;; *) false ;; esac' \
  '! dotfiles cockpit --no-open nimporte >/dev/null 2>&1' \
  '[ "$(ck -H "Authorization: Bearer $TOK1" "$CK_API/status")" = 401 ]' \
  '[ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/status")" = 200 ]'
ck_stop
mv "$ctx" "$ctx.off"
ck_start --port 0
A="Authorization: Bearer $CK_TOK"; code="$(ck -H "$A" "$CK_API/status")"
check "dépôt injoignable : le cockpit démarre en lecture seule sur son clone, et le dit" \
  '[ "$code" = 200 ]' '[ "$(jq -r ".repo.cloned, .sync.ok" "$T/ck.body" | paste -sd" " -)" = "true false" ]' \
  'has "$(cat "$T/cockpit.log")" "lecture seule"'
code="$(ck -X POST -H "Origin: http://127.0.0.1:$CK_PORT" -H "$A" "$CK_API/refresh")"
mv "$ctx.off" "$ctx"
code2="$(ck -X POST -H "Origin: http://127.0.0.1:$CK_PORT" -H "$A" "$CK_API/refresh")"
check "rafraîchir hors ligne : 502 avec l'état ; une fois le dépôt revenu, le clone est de nouveau à jour" \
  '[ "$code" = 502 ]' '[ "$code2" = 200 ] && [ "$(jq -r .sync.ok "$T/ck.body")" = true ]'
ck_stop
git -C "$cclone" remote set-url origin "$T/ailleurs.git"
out="$(dotfiles cockpit --no-open --port 0 2>&1 </dev/null)"; rc=$?
git -C "$cclone" remote set-url origin "$ctx"
check "un clone qui pointe vers un autre dépôt est refusé, jamais supprimé" \
  '[ $rc != 0 ] && has "$out" "autre dépôt"' '[ -f "$cclone/AGENTS.md" ]'
P=$((20000 + RANDOM % 20000))
out="$(dotfiles set cockpit port 80 2>&1)"; rc=$?
check "set cockpit port : refuse les valeurs invalides, note le port, utilisé au lancement" \
  '[ $rc != 0 ] && ! dotfiles set cockpit port abc >/dev/null 2>&1' \
  'dotfiles set cockpit port "$P" >/dev/null && grep -q "^cockpit_port = $P" "$cfg"'
ck_start
check "le port du réglage est celui du lancement" '[ "$CK_PORT" = "$P" ]'
ck_stop
S="$(dotfiles status --json)"; m="$(menu)"
check "la barre des menus propose d'ouvrir le cockpit (dans un terminal, pour pouvoir l'arrêter) ; les propositions à relire s'y ouvrent" \
  '[ "$(js .cockpit)" = true ]' 'has "$m" "Ouvrir le cockpit"' 'printf "%s" "$m" | grep "Ouvrir le cockpit" | grep -q "param1=cockpit .*terminal=true"' \
  '! printf "%s" "$m" | grep -q "de la revue à relire" || printf "%s" "$m" | grep "de la revue à relire" | grep -q "param1=cockpit param2=relire"' \
  'b="$(dotfiles brain status 2>&1)"; ! has "$b" "de revue à relire" || has "$b" "de revue à relire → dotfiles cockpit relire"'
dotfiles module remove cockpit >/dev/null 2>&1
S="$(dotfiles status --json)"
check "module remove cockpit : interface retirée, clone gardé, plus d'entrée de menu" \
  'grep -q "^cockpit = false" "$cfg"' '[ ! -e "$cui" ] && [ -f "$cclone/AGENTS.md" ]' \
  '! dotfiles cockpit --no-open >/dev/null 2>&1' '[ "$(js .cockpit)" = false ] && ! has "$(menu)" "Ouvrir le cockpit"'
dotfiles module add cockpit >/dev/null 2>&1 </dev/null
check "module add cockpit de nouveau : réactivé" 'grep -q "^cockpit = true" "$cfg" && [ -s "$cui/app.js" ]'
unset DOTFILES_COCKPIT_SRC

journey "Je lis mon contenu dans le cockpit : mémoire, skills, casquettes, connecteurs (lecture seule, ADR 0005)"
# seed2 DIR : un dépôt de contexte de test (faits, skills, casquettes, connecteurs, usage)
seed2() {
  local d="$1" now; now="$(date +%s)"
  mkdir -p "$d/memoire/commun" "$d/memoire/pro" "$d/memoire/perso" "$d/skills/ranger" "$d/skills/vieille" "$d/skills/fraiche" "$d/skills/epinglee" "$d/acces" "$d/.usage"
  printf '# Qui je suis\nRègles communes.\n' > "$d/AGENTS.md"
  printf '[pro]\ncomptes = ["gitlab-pro", "litellm"]\npasserelle = "litellm"\nconnecteurs = ["gitlab"]\n\n[perso]\ncomptes = ["github-perso"]\nconnecteurs = []\n' > "$d/casquettes.toml"
  printf -- '---\nsource: Camille\nepingle: true\nbloc: profil\n---\nToujours répondre en français.\n' > "$d/memoire/commun/regle.md"
  printf -- '---\nsource: Camille\nepingle: true\nbloc: notes\nresume: Rapport de la CI\n---\nLa CI utilise <b>gras</b> & <script>alert(1)</script> pour le rapport.\n\nDeuxième ligne.\n' > "$d/memoire/pro/ci.md"
  printf -- '---\nsource: Camille\nstatut: remplace\n---\nAncienne règle de la CI.\n' > "$d/memoire/pro/ancien.md"
  printf -- '---\nsource: Camille\nepingle: true\n---\nLe jeton de test est ghp_%s pour le dépôt.\n' "abcdefghijklmnopqrstuvwxyz0123456789" > "$d/memoire/pro/secret.md"
  { printf -- '---\nsource: Camille\nepingle: true\n---\n'; python3 -c "print(' '.join('mot%d' % i for i in range(700)))"; } > "$d/memoire/perso/gros.md"
  for s in ranger vieille fraiche; do
    printf -- '---\nname: %s\ndescription: Skill %s de test\n---\nÉtapes.\n' "$s" "$s" > "$d/skills/$s/SKILL.md"
  done
  printf -- '---\nname: epinglee\ndescription: Skill epinglee de test\nepingle: true\n---\nÉtapes.\n' > "$d/skills/epinglee/SKILL.md"
  { for x in "ranger 20" "vieille 45" "fraiche 2" "epinglee 100"; do set -- $x; printf '{"skill":"%s","ts":%d}\n' "$1" $((now - $2 * 86400)); done; } > "$d/.usage/mac.jsonl"
  cat > "$d/acces/connecteurs.toml" <<'TOML'
[[mcp]]
name = "gitlab"
command = ["npx", "-y", "gitlab-mcp"]
casquette = "pro"
portee = "local"
vars = { GITLAB_URL = "https://gitlab.entreprise.example" }
secrets = { GITLAB_TOKEN = "mcp-pro-gitlab" }

[[mcp]]
name = "notion"
url = "https://mcp.notion.example/mcp"
portee = "distant"

[[mcp]]
name = "interne"
url = "https://utilisateur:motdepasse-visible@mcp.interne.example/x"
casquette = "perso"
portee = "distant"
TOML
}
ck_start_at() {  # ck_start_at DÉPÔT NOM : le cockpit sur un autre dépôt de contexte, avec son propre clone
  : > "$T/cockpit.log"; local i=0
  DOTFILES_COCKPIT_REMOTE="$1" DOTFILES_COCKPIT_STATE="$T/cockpit-$2" DOTFILES_COCKPIT_UI="$cui" \
    python3 "$HOME/.local/bin/dotfiles-cockpit" --no-open --port 0 >"$T/cockpit.log" 2>&1 </dev/null &
  CK_PID=$!
  while [ $i -lt 60 ] && ! grep -q 'Cockpit prêt' "$T/cockpit.log" && kill -0 $CK_PID 2>/dev/null; do sleep 0.2; i=$((i + 1)); done
  CK_URL="$(sed -n 's/^Cockpit prêt : //p' "$T/cockpit.log")"
  CK_PORT="$(printf '%s' "$CK_URL" | sed -n 's|^http://127.0.0.1:\([0-9]*\)/.*|\1|p')"; CK_TOK="${CK_URL##*#token=}"; CK_TOK="${CK_TOK%%&*}"; CK_API="http://127.0.0.1:$CK_PORT/api/v1"
}
cg() { rcurl -s -H "Authorization: Bearer $CK_TOK" "$CK_API/$1"; }
FAKE_TOKEN="ghp_abcdefghijklmnopqrstuvwxyz0123456789"; INTERNE_PW="motdepasse-visible"
full="$T/context-full.git"; fseed="$T/context-full-seed"
git init -q --bare -b main "$full" && git init -q -b main "$fseed" && seed2 "$fseed"
git -C "$fseed" add -A && git -C "$fseed" -c user.name=t -c user.email=t@t.example commit -qm init && git -C "$fseed" push -q "$full" main
ck_start_at "$full" full
ALL="$(cg memoire; cg 'memoire/fait?path=memoire/pro/secret.md'; cg memoire/fait?path=memoire/pro/ci.md; cg alertes; cg skills; cg casquettes; cg connecteurs; cat "$T/cockpit.log")"
check "mémoire : les faits de toutes les casquettes, les jauges du budget de 4 000 caractères, le dépassement signalé" \
  '[ "$(cg memoire | jq ".faits | length")" = 5 ] && [ "$(cg memoire | jq .budget)" = 4000 ]' \
  '[ "$(cg memoire | jq -r "[.jauges[].name] | join(\",\")")" = "commun,pro,perso" ]' \
  '[ "$(cg memoire | jq "[.jauges[] | select(.name == \"perso\")][0] | .total > 4000 and (.problems | length) > 0")" = true ]' \
  '[ "$(cg memoire | jq "[.jauges[] | select(.name == \"commun\")][0].total < 4000")" = true ]'
check "filtre de casquette : celle-ci et commun (chargés ensemble), sa jauge seulement ; la recherche porte sur le texte" \
  '[ "$(cg "memoire?casquette=pro" | jq -r "[.faits[].id] | sort | join(\",\")")" = "ancien,ci,regle,secret" ]' \
  '[ "$(cg "memoire?casquette=pro" | jq -r "[.jauges[].name] | join(\",\")")" = pro ]' \
  '[ "$(cg "memoire?q=fran%C3%A7ais" | jq -r "[.faits[].id] | join(\",\")")" = regle ]' \
  '[ "$(cg "memoire?q=introuvable" | jq ".faits | length")" = 0 ]'
check "fait : texte intact (le navigateur l'échappe), en-tête, problèmes de lint ; un chemin inconnu ou hors du dépôt → 404" \
  '[ "$(cg "memoire/fait?path=memoire/pro/ci.md" | jq -r .texte | head -1)" = "La CI utilise <b>gras</b> & <script>alert(1)</script> pour le rapport." ]' \
  '[ "$(cg "memoire/fait?path=memoire/pro/ci.md" | jq -r .entete.bloc)" = notes ]' \
  '[ "$(cg memoire | jq -r "[.faits[] | select(.id == \"ci\")][0] | .resume, .epingle, .bloc" | paste -sd"|" -)" = "Rapport de la CI|true|notes" ]' \
  '[ "$(cg memoire | jq -r "[.faits[] | select(.id == \"ancien\")][0] | .statut, .epingle" | paste -sd"|" -)" = "remplace|false" ]' \
  '[ "$(cg "memoire/fait?path=memoire/pro/ancien.md" | jq "[.problemes[].message | select(test(\"remplacé\"))] | length")" = 1 ]' \
  '[ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/memoire/fait?path=../../etc/passwd")" = 404 ]' \
  '[ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/memoire/fait?path=AGENTS.md")" = 404 ]'
check "un fait qui contient un secret n'est jamais rendu : ni le texte, ni le résumé, ni l'en-tête, nulle part (régression possible)" \
  '[ "$(cg "memoire/fait?path=memoire/pro/secret.md" | jq -r ".texte, (.masque | length), (.entete | length)" | paste -sd" " -)" = " 1 0" ]' \
  '[ "$(cg memoire | jq -r "[.faits[] | select(.id == \"secret\")][0] | .resume, (.masque | length)" | paste -sd" " -)" = " 1" ]' \
  '! printf "%s" "$ALL" | grep -qF "$FAKE_TOKEN"'
check "skills : dernier usage et fraîcheur (14 jours : à surveiller, 30 : à archiver, épinglée : jamais)" \
  '[ "$(cg skills | jq -r "[.skills[] | .name + \"=\" + .etat] | join(\",\")")" = "epinglee=epinglee,fraiche=ok,ranger=a_surveiller,vieille=a_archiver" ]' \
  '[ "$(cg skills | jq -r ".skills[] | select(.name == \"ranger\") | .jours, .avant_archivage" | paste -sd" " -)" = "20 10" ]' \
  '[ "$(cg skills | jq -r ".skills[] | select(.name == \"fraiche\") | .dernier_usage")" = "$(date -u -d "-2 days" +%F 2>/dev/null || date -u -v-2d +%F)" ]' \
  '[ "$(cg skills | jq ".avertissement_apres, .archivage_apres" | paste -sd" " -)" = "14 30" ]'
mkdir -p "$HOME/.local/state/dotfiles"; printf '{"ts":%s,"skill":"vieille","casquette":"commun"}\n' "$(date +%s)" > "$HOME/.local/state/dotfiles/usage.jsonl"
check "skills : l'usage noté sur ce Mac compte tout de suite, sans attendre qu'une revue le verse au dépôt" \
  '[ "$(cg skills | jq -r ".skills[] | select(.name == \"vieille\") | .etat, .dernier_usage" | paste -sd" " -)" = "ok $(date -u +%F)" ]'
rm -f "$HOME/.local/state/dotfiles/usage.jsonl"
check "casquettes : comptes, passerelle et connecteurs déclarés, nombre de faits ; commun toujours là" \
  '[ "$(cg casquettes | jq -r "[.casquettes[].name] | join(\",\")")" = "commun,pro,perso" ]' \
  '[ "$(cg casquettes | jq -r ".casquettes[] | select(.name == \"pro\") | (.comptes | join(\"+\")), .passerelle, (.connecteurs | join(\"+\")), .faits" | paste -sd" " -)" = "gitlab-pro+litellm litellm gitlab 3" ]'
check "connecteurs : portée, cible, noms des variables et des secrets (jamais leur valeur), identifiants d'adresse retirés ; filtre par casquette" \
  '[ "$(cg connecteurs | jq ".connecteurs | length")" = 3 ]' \
  '[ "$(cg connecteurs | jq -r ".connecteurs[] | select(.name == \"gitlab\") | .casquette, .portee, .cible, (.variables | join(\",\")), (.secrets | join(\",\"))" | paste -sd"|" -)" = "pro|local|npx -y gitlab-mcp|GITLAB_URL|mcp-pro-gitlab" ]' \
  '[ "$(cg connecteurs | jq -r ".connecteurs[] | select(.name == \"interne\") | .cible")" = "https://mcp.interne.example/x" ] && ! printf "%s" "$ALL" | grep -qF "$INTERNE_PW"' \
  '[ "$(cg "connecteurs?casquette=pro" | jq -r "[.connecteurs[].name] | sort | join(\",\")")" = "gitlab,notion" ]'
check "alertes du lint : erreurs et alertes, sans jamais afficher la valeur trouvée" \
  '[ "$(cg alertes | jq ".erreurs >= 2 and .alertes >= 1")" = true ]' \
  'cg alertes | jq -e "[.problemes[] | select(.fichier | test(\"secret.md\"))] | length > 0" >/dev/null' \
  'cg alertes | jq -e "[.problemes[] | select(.message | test(\"budget dépassé\"))] | length == 1" >/dev/null'
check "activité : les derniers commits du clone (date, auteur, sujet), n borné, rien sans jeton ni en écriture" \
  '[ "$(cg activite | jq -r ".commits[0] | .sujet, .auteur" | paste -sd" " -)" = "init t" ]' \
  'cg activite | jq -e ".commits[0] | (.sha | test(\"^[0-9a-f]{7,}$\")) and (.date | test(\"^[0-9]{4}-[0-9]{2}-[0-9]{2}T\"))" >/dev/null' \
  '[ "$(cg "activite?n=1" | jq ".commits | length")" = 1 ] && [ "$(cg "activite?n=abc" | jq ".commits | length")" -ge 1 ]' \
  '[ "$(ck "$CK_API/activite")" = 401 ] && [ "$(ck -X POST -H "Origin: http://127.0.0.1:$CK_PORT" -H "Authorization: Bearer $CK_TOK" "$CK_API/activite")" = 405 ]'
git -C "$fseed" -c user.name="Moi $FAKE_TOKEN" -c user.email=t@t.example commit -q --allow-empty -m "$(printf 'Jeton %s dans le sujet\033[31m et couleur' "$FAKE_TOKEN")" && git -C "$fseed" push -q "$full" main
rcurl -s -X POST -H "Origin: http://127.0.0.1:$CK_PORT" -H "Authorization: Bearer $CK_TOK" "$CK_API/refresh" >/dev/null
check "activité : un sujet ou un auteur qui contient un secret n'est jamais rendu, les caractères de contrôle sont retirés" \
  '[ "$(cg activite | jq -r ".commits[0].sujet")" = "(sujet masqué)" ]' \
  '! cg activite | grep -qF "$FAKE_TOKEN"' \
  '! cg activite | jq -r ".commits[].sujet, .commits[].auteur" | grep -q "$(printf "\033")"'
rm -f "$HOME/.local/state/dotfiles/status.json"
check "GET /api/v1/mac sans état calculé : disponible false, jamais une erreur (#225)" \
  '[ "$(cg mac | jq -c "{disponible, raison}")" = "{\"disponible\":false,\"raison\":\"absent\"}" ]' '[ "$(ck "$CK_API/mac")" = 401 ]'
mac_status_fixture "$HOME/.local/state/dotfiles"
check "GET /api/v1/mac : niveau, compteurs, jetons qui expirent ; ni chemin, ni nom de paquet, ni jeton sans souci" \
  '[ "$(cg mac | jq -c "{niveau, absents, hors_catalogue, brew, dotfiles, export_jours, export_rappel}")" = "{\"niveau\":\"alert\",\"absents\":2,\"hors_catalogue\":1,\"brew\":1,\"dotfiles\":2,\"export_jours\":40,\"export_rappel\":true}" ]' \
  '[ "$(cg mac | jq -r "[.jetons[].nom] | join(\",\")")" = "gitlab-pro,github-perso" ]' \
  '! cg mac | grep -Eq "/Users/|com.secret.app|outil-absent|hors-cat|calme"'
fclone="$T/cockpit-full/context"
check "lire ne change rien au clone : aucun fichier écrit, rien à commiter" \
  '[ "$(git -C "$fclone" status --porcelain | wc -l | tr -d " ")" = 0 ]' '[ ! -d "$fclone/.compile" ]'
check "toutes ces lectures exigent le jeton" \
  '[ "$(ck "$CK_API/memoire")" = 401 ] && [ "$(ck "$CK_API/skills")" = 401 ] && [ "$(ck "$CK_API/connecteurs")" = 401 ] && [ "$(ck "$CK_API/alertes")" = 401 ]' \
  '[ "$(ck -X POST -H "Origin: http://127.0.0.1:$CK_PORT" -H "Authorization: Bearer $CK_TOK" "$CK_API/memoire")" = 405 ]'
ck_stop
empty="$T/context-empty.git"; eseed="$T/context-empty-seed"
git init -q --bare -b main "$empty" && git init -q -b main "$eseed" && echo "# vide" > "$eseed/AGENTS.md"
git -C "$eseed" add -A && git -C "$eseed" -c user.name=t -c user.email=t@t.example commit -qm init && git -C "$eseed" push -q "$empty" main
ck_start_at "$empty" empty
check "dépôt sans contenu (file vide) : des listes vides, jamais d'erreur" \
  '[ "$(cg memoire | jq -r "(.faits | length), (.jauges | length)" | paste -sd" " -)" = "0 1" ]' \
  '[ "$(cg skills | jq ".skills | length")" = 0 ] && [ "$(cg connecteurs | jq ".connecteurs | length")" = 0 ]' \
  '[ "$(cg casquettes | jq ".casquettes | length")" = 1 ] && [ "$(cg alertes | jq .erreurs)" = 0 ]'
ck_stop
check "lecteur de TOML de secours (Python avant 3.11) : mêmes résultats que tomllib sur les fichiers du dépôt de contexte" \
  'python3 -I -c "
import importlib.util, sys
spec = importlib.util.spec_from_file_location(\"c\", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
for f in sys.argv[2:]:
    t = open(f, encoding=\"utf-8\").read()
    assert m.parse_toml(t) == m.parse_toml(t, fallback=True), f
" "$HOME/.local/lib/dotfiles/contexte.py" "$fseed/casquettes.toml" "$fseed/acces/connecteurs.toml"'

journey "Je relis les propositions de la revue et l'inbox dans le cockpit : accepter, éditer, refuser, classer (ADR 0005)"
rv="$T/context-revue.git"; rvseed="$T/context-revue-seed"
rg() { git -C "$rvseed" -c user.name=t -c user.email=t@t.example "$@"; }
fact() { mkdir -p "$(dirname "$rvseed/$1")"; printf -- '---\nsource: revue\nresume: %s\n---\n%s\n' "$2" "$3" > "$rvseed/$1"; }
rbranch() {  # rbranch NOM : commite ce qui a changé sur revue/mac/NOM, pousse, revient sur main
  rg checkout -q -b "revue/mac/$1" && rg add -A && rg commit -qm "revue : $1" && rg push -q "$rv" "revue/mac/$1" && rg checkout -q main
}
git init -q --bare -b main "$rv"; git init -q -b main "$rvseed"
mkdir -p "$rvseed/inbox" "$rvseed/memoire/pro"
printf '# Qui je suis\n' > "$rvseed/AGENTS.md"; printf '[pro]\ncomptes = []\n' > "$rvseed/casquettes.toml"
fact memoire/pro/outil.md "Outil de build" "Le build passe par make."
printf 'Penser au certificat du proxy.\n' > "$rvseed/inbox/Idée Proxy.md"
printf 'Note à jeter.\n' > "$rvseed/inbox/jeter.md"
printf 'Le jeton est ghp_%s ici.\n' "abcdefghijklmnopqrstuvwxyz0123456789" > "$rvseed/inbox/secret.md"
rg add -A; rg commit -qm init; rg push -q "$rv" main
fact memoire/pro/ci.md "Rapport de la CI" "La CI écrit son rapport dans dist."; rbranch ajout
fact memoire/pro/corrige.md "À corriger" "Texte proposé par la revue."; rbranch edite
fact memoire/pro/refus.md "À refuser" "Rien d'utile."; rbranch refus
fact memoire/pro/fuite.md "Fuite" "Le jeton est $FAKE_TOKEN ici."; rbranch fuite
printf '# Règles réécrites\n' > "$rvseed/AGENTS.md"; rbranch horsperimetre
ln -s /etc/passwd "$rvseed/memoire/pro/lien.md"; rbranch lien
mkdir -p "$rvseed/pro/journal"; printf -- '- Rien à signaler.\n' > "$rvseed/pro/journal/2026-12.md"; rbranch vault
ibranch() {  # ibranch NOM : comme rbranch, sur ingest/mac/NOM
  rg checkout -q -b "ingest/mac/$1" && rg add -A && rg commit -qm "ingest : $1" && rg push -q "$rv" "ingest/mac/$1" && rg checkout -q main
}
mkdir -p "$rvseed/projets"; printf -- '---\ncasquette: pro\ndepots: nouveau\n---\n# Nouveau\n\n- Quoi : un projet de test.\n' > "$rvseed/projets/nouveau.md"; ibranch fiche
mkdir -p "$rvseed/projets/dossier"; printf 'Pas une fiche.\n' > "$rvseed/projets/dossier/autre.md"; ibranch horsfiche
mkdir -p "$rvseed/projets"; printf -- '---\ncasquette: pro\n---\n# Par la revue\n' > "$rvseed/projets/parrevue.md"; rbranch projet
fact memoire/pro/outil.md "Outil de build" "Le build passe par just."; rbranch conflit
fact memoire/pro/outil.md "Outil de build" "Le build passe par ninja."; rg commit -qam "outil"; rg push -q "$rv" main

acc="$(sed -n 's/^ *brain_account = "\(.*\)"$/\1/p' "$cfg")"
# Comme dotfiles cockpit : l'identité est celle du compte git du module brain
export DOTFILES_COCKPIT_GIT_INCLUDE="$HOME/.config/git/accounts/$acc.gitconfig"
ck_start_at "$rv" revue
unset DOTFILES_COCKPIT_GIT_INCLUDE
cp_() { ck -X POST -H "Origin: http://127.0.0.1:$CK_PORT" -H "Authorization: Bearer $CK_TOK" -d "$2" "$CK_API/$1"; }  # POST : code HTTP, corps dans ck.body
br() { cg propositions | jq -r --arg n "revue/mac/$1" '.branches[] | select(.name == $n) | .sha'; }
rmain() { git --git-dir="$rv" rev-parse main; }
rclone="$T/cockpit-revue/context"
L="$(cg propositions)"
check "liste : les branches revue/ non fusionnées et les notes de inbox/, avec leur état (conflit, contrôle refusé)" \
  '[ "$(printf "%s" "$L" | jq -r "[.branches[].name | ltrimstr(\"revue/mac/\")] | join(\",\")")" = "ingest/mac/fiche,ingest/mac/horsfiche,ajout,conflit,edite,fuite,horsperimetre,lien,projet,refus,vault" ]' \
  '[ "$(printf "%s" "$L" | jq -r "[.branches[] | select(.conflit) | .name] | join(\",\")")" = "revue/mac/conflit" ]' \
  '[ "$(printf "%s" "$L" | jq -r "[.branches[] | select(.bloques > 0) | .name | ltrimstr(\"revue/mac/\")] | join(\",\")")" = "ingest/mac/horsfiche,fuite,horsperimetre,lien,projet" ]' \
  '[ "$(printf "%s" "$L" | jq -r "[.inbox[].path] | join(\",\")")" = "inbox/Idée Proxy.md,inbox/jeter.md,inbox/secret.md" ]'
D="$(cg "propositions/branche?name=revue/mac/ajout")"
check "détail : diff lisible et une phrase de résumé par fichier" \
  '[ "$(printf "%s" "$D" | jq -r ".fichiers[0].resume")" = "Ajoute le fait « ci » (casquette pro) : Rapport de la CI." ]' \
  'printf "%s" "$D" | jq -e ".fichiers[0].diff | index(\"+La CI écrit son rapport dans dist.\")" >/dev/null' \
  '[ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/propositions/branche?name=main")" = 404 ]' \
  'cg "propositions/branche?name=revue/mac/vault" | jq -e ".fichiers[0] | (.path == \"pro/journal/2026-12.md\" and (.blocage | length) == 0)" >/dev/null'
# Analyse gardée tant que ni la branche ni main ne bougent : elle suit l'une et l'autre (lecture rapide, #53)
cg propositions >/dev/null; cg "propositions/branche?name=revue/mac/vault" >/dev/null   # en cache
rg checkout -q revue/mac/vault && printf -- '- Deux.\n' > "$rvseed/pro/journal/2026-11.md" && rg add -A && rg commit -qm "revue : vault 2" \
  && rg push -q "$rv" revue/mac/vault && rg checkout -q main
cp_ refresh '{}' >/dev/null
check "liste et détail suivent une branche qui avance, malgré l'analyse gardée" \
  '[ "$(cg propositions | jq ".branches[] | select(.name == \"revue/mac/vault\") | .fichiers")" = 2 ]' \
  '[ "$(cg "propositions/branche?name=revue/mac/vault" | jq ".fichiers | length")" = 2 ]'
rg checkout -q revue/mac/vault && rg reset -q --hard HEAD~1 && rg push -qf "$rv" revue/mac/vault && rg checkout -q main
cp_ refresh '{}' >/dev/null
F="$(cg "propositions/branche?name=revue/mac/fuite"; printf "%s" "$L")"; sfuite="$(br fuite)"; before="$(rmain)"
c1="$(cp_ propositions/accepter "{\"name\":\"revue/mac/fuite\",\"sha\":\"$sfuite\"}")"; k1="$(jq -r .error "$T/ck.body")"
check "secret dans une proposition : jamais affiché (ni diff, ni texte, ni résumé), acceptation refusée" \
  '[ "$(printf "%s" "$F" | grep -cF "$FAKE_TOKEN")" = 0 ]' \
  'cg "propositions/branche?name=revue/mac/fuite" | jq -e ".fichiers[0] | (.diff == [] and .texte == \"\" and (.blocage | length) > 0)" >/dev/null' \
  '[ "$c1 $k1" = "409 checks" ] && [ "$(rmain)" = "$before" ]'
c1="$(cp_ propositions/accepter "{\"name\":\"revue/mac/horsperimetre\",\"sha\":\"$(br horsperimetre)\"}")"
c2="$(cp_ propositions/accepter "{\"name\":\"revue/mac/lien\",\"sha\":\"$(br lien)\"}")"
c3="$(cp_ propositions/accepter "{\"name\":\"revue/mac/ajout\",\"sha\":\"0000000000000000000000000000000000000000\"}")"; k3="$(jq -r .error "$T/ck.body")"
check "casquettes d'une proposition : le dossier de memoire/<casquette>/, l'en-tête d'une fiche projet" \
  '[ "$(printf "%s" "$L" | jq -r ".branches[] | select(.name == \"ingest/mac/fiche\") | .casquettes | join(\",\")")" = "pro" ]' \
  '[ "$(printf "%s" "$L" | jq -r ".branches[] | select(.name == \"revue/mac/ajout\") | .casquettes | join(\",\")")" = "pro" ]'
check "périmètre : une fiche projet passe par une branche ingest/, jamais par une branche revue/ ni en sous-dossier" \
  'cg "propositions/branche?name=ingest/mac/fiche" | jq -e ".fichiers[0] | (.path == \"projets/nouveau.md\" and (.blocage | length) == 0)" >/dev/null' \
  'cg "propositions/branche?name=ingest/mac/horsfiche" | jq -e ".fichiers[0].blocage | length > 0" >/dev/null' \
  'cg "propositions/branche?name=revue/mac/projet" | jq -e ".fichiers[0].blocage | length > 0" >/dev/null'
check "refus d'accepter : fichier hors du périmètre de la revue, lien symbolique, branche qui a changé depuis la lecture" \
  '[ "$c1 $c2 $c3 $k3" = "409 409 409 changed" ] && [ "$(rmain)" = "$before" ]'
c1="$(cp_ propositions/accepter "{\"name\":\"revue/mac/conflit\",\"sha\":\"$(br conflit)\"}")"; k1="$(jq -r .error "$T/ck.body")"
check "conflit avec main : refusé, rien n'est modifié, le clone reste propre" \
  '[ "$c1 $k1" = "409 conflict" ] && [ "$(rmain)" = "$before" ]' \
  '[ -z "$(git -C "$rclone" status --porcelain)" ] && [ ! -e "$rclone/.git/MERGE_HEAD" ]'
sajout="$(br ajout)"
printf '#!/bin/sh\nexit 1\n' > "$rv/hooks/pre-receive"; chmod +x "$rv/hooks/pre-receive"
git --git-dir="$rv" config core.hooksPath "$rv/hooks"   # le hooksPath global (dotfiles) masquerait ce hook
c1="$(cp_ propositions/accepter "{\"name\":\"revue/mac/ajout\",\"sha\":\"$sajout\"}")"; k1="$(jq -r .error "$T/ck.body")"
rm "$rv/hooks/pre-receive"; git --git-dir="$rv" config --unset core.hooksPath
check "push refusé : l'erreur est dite, rien n'est fusionné, le clone revient au dépôt" \
  '[ "$c1 $k1" = "409 push_rejected" ] && [ "$(rmain)" = "$before" ]' \
  '[ "$(git -C "$rclone" rev-parse HEAD)" = "$before" ] && [ -z "$(git -C "$rclone" status --porcelain)" ]'
c1="$(cp_ propositions/accepter "{\"name\":\"revue/mac/ajout\",\"sha\":\"$sajout\"}")"
check "accepter : fusion --no-ff dans main puis push ; la branche n'est plus à relire" \
  '[ "$c1" = 200 ]' '[ "$(git --git-dir="$rv" rev-parse main^2)" = "$sajout" ]' \
  'git --git-dir="$rv" cat-file -e main:memoire/pro/ci.md' '[ -z "$(br ajout)" ]' \
  '[ "$(git --git-dir="$rv" log -1 --format=%ae main)" = "$(git config -f "$HOME/.config/git/accounts/$acc.gitconfig" user.email)" ]'
sfiche="$(cg propositions | jq -r '.branches[] | select(.name == "ingest/mac/fiche") | .sha')"
c1="$(cp_ propositions/accepter "{\"name\":\"ingest/mac/fiche\",\"sha\":\"$sfiche\"}")"
check "accepter une branche ingest/ : la fiche projet entre dans main" \
  '[ "$c1" = 200 ]' 'git --git-dir="$rv" cat-file -e main:projets/nouveau.md'
sed1="$(br edite)"; before="$(rmain)"
c1="$(cp_ propositions/accepter "{\"name\":\"revue/mac/edite\",\"sha\":\"$sed1\",\"edits\":{\"memoire/pro/corrige.md\":\"---\\nsource: revue\\n---\\n$FAKE_TOKEN\\n\"}}")"
c2="$(cp_ propositions/accepter "{\"name\":\"revue/mac/edite\",\"sha\":\"$sed1\",\"edits\":{\"AGENTS.md\":\"pirate\"}}")"; k2="$(jq -r .error "$T/ck.body")"
c3="$(cp_ propositions/accepter "{\"name\":\"revue/mac/edite\",\"sha\":\"$sed1\",\"edits\":{\"memoire/pro/corrige.md\":\"sans en-tête\\n\"}}")"
check "éditer : secret, autre fichier que ceux de la branche ou erreur de lint → refusé, rien n'est poussé" \
  '[ "$c1 $c2 $k2 $c3" = "409 409 not_editable 409" ] && [ "$(rmain)" = "$before" ]' \
  '[ -z "$(git -C "$rclone" status --porcelain)" ]'
c1="$(cp_ propositions/accepter "{\"name\":\"revue/mac/edite\",\"sha\":\"$sed1\",\"edits\":{\"memoire/pro/corrige.md\":\"---\\nsource: revue\\n---\\nTexte corrigé avant d'accepter.\\n\"}}")"
check "éditer avant d'accepter : la fusion porte le texte corrigé" \
  '[ "$c1" = 200 ] && git --git-dir="$rv" show main:memoire/pro/corrige.md | grep -q "Texte corrigé avant"' \
  '[ "$(git --git-dir="$rv" rev-parse main^2)" = "$sed1" ]'
srefus="$(br refus)"; before="$(rmain)"
c1="$(cp_ propositions/refuser "{\"name\":\"revue/mac/refus\",\"sha\":\"$before\"}")"
c2="$(cp_ propositions/refuser "{\"name\":\"revue/mac/refus\",\"sha\":\"$srefus\"}")"
c3="$(cp_ propositions/refuser "{\"name\":\"main\",\"sha\":\"$before\"}")"
check "refuser : la branche distante est supprimée (si elle n'a pas bougé), main n'est pas touché" \
  '[ "$c1 $c2 $c3" = "409 200 404" ] && [ "$(rmain)" = "$before" ]' \
  '! git --git-dir="$rv" rev-parse -q --verify refs/heads/revue/mac/refus >/dev/null'
note_sha() { cg propositions | jq -r --arg p "$1" '.inbox[] | select(.path == $p) | .sha'; }
n="inbox/Idée Proxy.md"; sn="$(note_sha "$n")"
c1="$(cp_ inbox/classer "{\"path\":\"$n\",\"sha\":\"$sn\",\"casquette\":\"pro\",\"nom\":\"../../x\"}")"
c2="$(cp_ inbox/classer "{\"path\":\"$n\",\"sha\":\"$sn\",\"casquette\":\"inconnue\",\"nom\":\"proxy\"}")"
c3="$(cp_ inbox/classer "{\"path\":\"$n\",\"sha\":\"$sn\",\"casquette\":\"pro\",\"nom\":\"ci\"}")"; k3="$(jq -r .error "$T/ck.body")"
c4="$(cp_ inbox/classer "{\"path\":\"inbox/secret.md\",\"sha\":\"$(note_sha inbox/secret.md)\",\"casquette\":\"pro\",\"nom\":\"s\"}")"
check "classer : nom ou casquette invalide, fait déjà existant, secret → refusé ; la note masquée n'est pas rendue" \
  '[ "$c1 $c2 $c3 $k3 $c4" = "400 400 409 exists 409" ] && [ "$(rmain)" = "$before" ]' \
  '[ "$(cg propositions | grep -cF "$FAKE_TOKEN")" = 0 ]' \
  '[ "$(cg propositions | jq -r ".inbox[] | select(.path == \"$n\") | .nom")" = idee-proxy ]'
c1="$(cp_ inbox/classer "{\"path\":\"$n\",\"sha\":\"$sn\",\"casquette\":\"pro\",\"nom\":\"proxy\"}")"
check "classer : la note devient un fait de la casquette (en-tête complété) et quitte inbox/" \
  '[ "$c1" = 200 ]' \
  'git --git-dir="$rv" show main:memoire/pro/proxy.md | grep -q "^source: cockpit / inbox" && git --git-dir="$rv" show main:memoire/pro/proxy.md | grep -q "^resume: Penser au certificat du proxy."' \
  '! git --git-dir="$rv" cat-file -e "main:$n" 2>/dev/null'
c1="$(cp_ inbox/supprimer "{\"path\":\"inbox/jeter.md\",\"sha\":\"0000\"}")"
c2="$(cp_ inbox/supprimer "{\"path\":\"inbox/jeter.md\",\"sha\":\"$(note_sha inbox/jeter.md)\"}")"
c3="$(cp_ inbox/supprimer "{\"path\":\"memoire/pro/ci.md\",\"sha\":\"0000\"}")"
check "supprimer : une note de inbox/ seulement, et telle qu'elle a été lue" \
  '[ "$c1 $c2 $c3" = "409 200 409" ]' '! git --git-dir="$rv" cat-file -e main:inbox/jeter.md 2>/dev/null' \
  'git --git-dir="$rv" cat-file -e main:memoire/pro/ci.md'
echo local >> "$rclone/AGENTS.md"
c1="$(cp_ inbox/supprimer "{\"path\":\"inbox/secret.md\",\"sha\":\"$(git -C "$rclone" rev-parse HEAD:inbox/secret.md)\"}")"; k1="$(jq -r .error "$T/ck.body")"
check "clone modifié : aucune écriture, et la modification n'est pas écrasée" \
  '[ "$c1 $k1" = "409 diverged" ] && grep -q "^local$" "$rclone/AGENTS.md"'
git -C "$rclone" checkout -q -- AGENTS.md
mv "$rv" "$rv.off"
c1="$(cp_ inbox/supprimer "{\"path\":\"inbox/secret.md\",\"sha\":\"$(git -C "$rclone" rev-parse HEAD:inbox/secret.md)\"}")"; k1="$(jq -r .error "$T/ck.body")"
mv "$rv.off" "$rv"
check "hors ligne : écriture refusée" '[ "$c1 $k1" = "502 offline" ] && [ -f "$rclone/inbox/secret.md" ]'
check "écritures : jeton et Origin exigés, corps mal formé refusé" \
  '[ "$(ck -X POST -H "Origin: http://127.0.0.1:$CK_PORT" -d "{}" "$CK_API/propositions/accepter")" = 401 ]' \
  '[ "$(ck -X POST -H "Authorization: Bearer $CK_TOK" -d "{}" "$CK_API/inbox/supprimer")" = 403 ]' \
  '[ "$(cp_ propositions/accepter "pas du json")" = 400 ] && [ "$(cp_ inbox/supprimer "[1]")" = 400 ]'
ck_stop

journey "J'écris un fait et je corrige une skill dans le cockpit (ADR 0005)"
wr="$T/context-ecrit.git"; wseed="$T/context-ecrit-seed"
git init -q --bare -b main "$wr"; git init -q -b main "$wseed"
mkdir -p "$wseed/memoire/pro" "$wseed/skills/ranger"
printf '# Qui je suis\n' > "$wseed/AGENTS.md"; printf '[pro]\ncomptes = []\n\n[perso]\ncomptes = []\n' > "$wseed/casquettes.toml"
printf -- '---\nsource: revue\nresume: Outil de build\n---\nLe build passe par make.\n' > "$wseed/memoire/pro/outil.md"
printf -- '---\nname: ranger\ndescription: Ranger le depot.\n---\nRange.\n' > "$wseed/skills/ranger/SKILL.md"
git -C "$wseed" add -A && git -C "$wseed" -c user.name=t -c user.email=t@t.example commit -qm init && git -C "$wseed" push -q "$wr" main
export DOTFILES_COCKPIT_GIT_INCLUDE="$HOME/.config/git/accounts/$acc.gitconfig"
ck_start_at "$wr" ecrit
unset DOTFILES_COCKPIT_GIT_INCLUDE
wclone="$T/cockpit-ecrit/context"
wmain() { git --git-dir="$wr" rev-parse main; }
wshow() { git --git-dir="$wr" show "main:$1" 2>/dev/null; }
fbase() { cg "memoire/fait?path=$1" | jq -r .base; }
fjson() { jq -nc --arg t "$1" --arg c "${2:-pro}" '{casquette: $c, texte: $t, resume: "", bloc: "notes", epingle: false}'; }
werr() { jq -r .error "$T/ck.body"; }
c1="$(cp_ memoire/fait/creer "$(fjson "La CI écrit dans dist." | jq -c '. + {nom: "ci"}')")"
check "créer un fait : commit direct sur main, en-tête complété (source, résumé)" \
  '[ "$c1" = 200 ] && [ "$(jq -r .path "$T/ck.body")" = memoire/pro/ci.md ]' \
  'wshow memoire/pro/ci.md | grep -q "^source: manuel" && wshow memoire/pro/ci.md | grep -q "^resume: La CI écrit dans dist."' \
  '[ -z "$(git -C "$wclone" status --porcelain)" ]'
before="$(wmain)"
c1="$(cp_ memoire/fait/creer "$(fjson "Un autre." | jq -c '. + {nom: "ci"}')")"; k1="$(werr)"
c2="$(cp_ memoire/fait/creer "$(fjson "Le jeton est $FAKE_TOKEN ici." | jq -c '. + {nom: "fuite"}')")"; k2="$(werr)"; d2="$(cat "$T/ck.body")"
c3="$(cp_ memoire/fait/creer "$(fjson "x" | jq -c '. + {nom: "../x"}')")"
c4="$(cp_ memoire/fait/creer "$(fjson "x" inconnue | jq -c '. + {nom: "x"}')")"
c5="$(cp_ memoire/fait/creer "$(fjson "$(printf 'a%.0s' $(seq 1 4200))" | jq -c '. + {nom: "gros", epingle: true}')")"; k5="$(werr)"
check "refus à la création : nom pris, secret (jamais rendu), nom ou casquette invalide, budget dépassé ; rien n'est poussé" \
  '[ "$c1 $k1 $c2 $k2 $c3 $c4 $c5 $k5" = "409 exists 409 checks 400 400 409 budget" ] && [ "$(wmain)" = "$before" ]' \
  '! printf "%s" "$d2" | grep -qF "$FAKE_TOKEN"' '[ -z "$(git -C "$wclone" status --porcelain)" ]'
b="$(fbase memoire/pro/outil.md)"
c1="$(cp_ memoire/fait/corriger "$(fjson "Le build passe par just." | jq -c --arg b "$b" '. + {path: "memoire/pro/outil.md", base: $b}')")"
c2="$(cp_ memoire/fait/corriger "$(fjson "Le build passe par ninja." | jq -c --arg b "$b" '. + {path: "memoire/pro/outil.md", base: $b}')")"; k2="$(werr)"
check "corriger : avec le SHA lu ; 409 si le fichier a changé depuis" \
  '[ "$c1 $c2 $k2" = "200 409 changed" ]' 'wshow memoire/pro/outil.md | grep -q "par just" && wshow memoire/pro/outil.md | grep -q "^source: revue"'
git -C "$wseed" pull -q "$wr" main && echo "ailleurs" > "$wseed/autre.txt" && git -C "$wseed" add -A \
  && git -C "$wseed" -c user.name=t -c user.email=t@t.example commit -qm ailleurs && git -C "$wseed" push -q "$wr" main
b="$(fbase memoire/pro/outil.md)"
c1="$(cp_ memoire/fait/corriger "$(fjson "Le build passe par just." perso | jq -c --arg b "$b" '. + {path: "memoire/pro/outil.md", base: $b}')")"
check "main a avancé ailleurs : le cockpit le récupère, et changer de casquette déplace le fait" \
  '[ "$c1" = 200 ] && wshow memoire/perso/outil.md | grep -q "par just"' '! wshow memoire/pro/outil.md >/dev/null' 'wshow autre.txt >/dev/null'
before="$(wmain)"; b="$(fbase memoire/pro/ci.md)"
printf '#!/bin/sh\nexit 1\n' > "$wr/hooks/pre-receive"; chmod +x "$wr/hooks/pre-receive"
git --git-dir="$wr" config core.hooksPath "$wr/hooks"
c1="$(cp_ memoire/fait/archiver "{\"path\":\"memoire/pro/ci.md\",\"base\":\"$b\"}")"; k1="$(werr)"
rm "$wr/hooks/pre-receive"; git --git-dir="$wr" config --unset core.hooksPath
check "envoi refusé : l'erreur est dite, le clone revient au dépôt" \
  '[ "$c1 $k1" = "409 push_rejected" ] && [ "$(wmain)" = "$before" ] && [ -z "$(git -C "$wclone" status --porcelain)" ]'
c1="$(cp_ memoire/fait/archiver "{\"path\":\"memoire/pro/ci.md\",\"base\":\"$b\"}")"
check "archiver : le fait part dans archives/, rien n'est supprimé" \
  '[ "$c1" = 200 ] && wshow archives/memoire/pro/ci.md | grep -q "La CI écrit"' '! wshow memoire/pro/ci.md >/dev/null'
b="$(cg "skills/skill?name=ranger" | jq -r .base)"; before="$(wmain)"
skj() { jq -nc --arg b "$b" --arg t "$1" '{name: "ranger", base: $b, texte: $t}'; }
c1="$(cp_ skills/corriger "$(skj "$(printf -- '---\nname: autre\ndescription: x\n---\nRange.')")")"; k1="$(werr)"
c2="$(cp_ skills/corriger "$(skj "$(printf -- '---\nname: ranger\ndescription: Ranger.\n---\nJeton %s' "$FAKE_TOKEN")")")"; k2="$(werr)"
c3="$(cp_ skills/corriger "$(skj "$(printf -- '---\nname: ranger\ndescription: Ranger.\n---\nRange mieux.')")")"
check "corriger une skill : lint et secrets contrôlés avant le commit" \
  '[ "$c1 $k1 $c2 $k2 $c3" = "409 checks 409 checks 200" ] && wshow skills/ranger/SKILL.md | grep -q "Range mieux"' \
  '[ "$(wmain)" != "$before" ] && [ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/skills/skill?name=../x")" = 404 ]'
mv "$wr" "$wr.off"
c1="$(cp_ memoire/fait/creer "$(fjson "Hors ligne." | jq -c '. + {nom: "hl"}')")"; k1="$(werr)"
mv "$wr.off" "$wr"
check "hors ligne : rien n'est écrit" '[ "$c1 $k1" = "502 offline" ] && [ ! -e "$wclone/memoire/pro/hl.md" ]'
ck_stop

journey "Je gère mes casquettes et mes connecteurs dans le cockpit : ajouter, corriger, retirer (ADR 0005, #132)"
dr="$T/context-decl.git"; dseed="$T/context-decl-seed"
git init -q --bare -b main "$dr"; git init -q -b main "$dseed"
mkdir -p "$dseed/memoire/pro" "$dseed/acces"
printf '# Qui je suis\n' > "$dseed/AGENTS.md"
cat > "$dseed/casquettes.toml" <<'TOML'
# Casquettes de test : ce commentaire doit survivre
[pro]
comptes = ["gitlab-pro"]   # compte du boulot
connecteurs = ["gitlab", "notion"]

# Le perso
[perso]
comptes = []
connecteurs = []
TOML
cat > "$dseed/acces/connecteurs.toml" <<'TOML'
# Connecteurs de test
[[mcp]]
name = "gitlab"
command = ["npx", "-y", "gitlab-mcp"]
casquette = "pro"
portee = "local"
vars = { GITLAB_URL = "https://gitlab.entreprise.example" }   # adresse du serveur
secrets = { GITLAB_TOKEN = "mcp-pro-gitlab" }

# Notion : à retirer (#116)
[[mcp]]
name = "notion"
url = "https://mcp.notion.example/mcp"
casquette = "pro"
portee = "distant"
TOML
printf -- '---\nsource: revue\n---\nUn fait pro.\n' > "$dseed/memoire/pro/fait.md"
git -C "$dseed" add -A && git -C "$dseed" -c user.name=t -c user.email=t@t.example commit -qm init && git -C "$dseed" push -q "$dr" main
export DOTFILES_COCKPIT_GIT_INCLUDE="$HOME/.config/git/accounts/$acc.gitconfig"
ck_start_at "$dr" decl
unset DOTFILES_COCKPIT_GIT_INCLUDE
dclone="$T/cockpit-decl/context"
dmain() { git --git-dir="$dr" rev-parse main; }
dshow() { git --git-dir="$dr" show "main:$1" 2>/dev/null; }
derr() { jq -r .error "$T/ck.body"; }
cbase() { cg casquettes | jq -r .base; }
kbase() { cg connecteurs | jq -r .base; }
check "lecture : la base du fichier, ce qui empêche de retirer une casquette, de quoi corriger un connecteur" \
  '[ "$(cbase)" = "$(git -C "$dclone" rev-parse HEAD:casquettes.toml)" ]' \
  '[ "$(cg casquettes | jq -r ".casquettes[] | select(.name == \"pro\") | .bloquants | length")" -ge 2 ]' \
  '[ "$(cg casquettes | jq -r ".casquettes[] | select(.name == \"perso\") | .bloquants | length")" = 0 ]' \
  '[ "$(cg casquettes | jq -r ".declares | join(\",\")")" = "gitlab,notion" ]' \
  '[ "$(cg connecteurs | jq -r ".connecteurs[] | select(.name == \"gitlab\") | .edition.vars.GITLAB_URL, .edition.secrets.GITLAB_TOKEN, .masque" | paste -sd" " -)" = "https://gitlab.entreprise.example mcp-pro-gitlab false" ]'
b="$(cbase)"; before="$(dmain)"
c1="$(cp_ casquettes/creer "$(jq -nc --arg b "$b" '{nom: "asso", base: $b}')")"
c2="$(cp_ casquettes/creer "$(jq -nc --arg b "$b" '{nom: "asso", base: $b}')")"; k2="$(derr)"
check "créer une casquette : section ajoutée, commentaires gardés, commit direct sur main" \
  '[ "$c1" = 200 ] && [ "$(dmain)" != "$before" ]' \
  'dshow casquettes.toml | grep -q "^# Casquettes de test : ce commentaire doit survivre" && dshow casquettes.toml | grep -q "# compte du boulot"' \
  'dshow casquettes.toml | grep -q "^\[asso\]" && [ "$c2 $k2" = "409 changed" ]' \
  'dshow casquettes.toml | grep -q "^symbole = \"▲\"" && dshow casquettes.toml | grep -q "^couleur = \"cyan-vif\""' \
  '[ -z "$(git -C "$dclone" status --porcelain)" ]'
b="$(cbase)"; before="$(dmain)"
nom() { cp_ casquettes/creer "$(jq -nc --arg b "$b" --arg n "$1" '{nom: $n, base: $b}')"; }
c1="$(nom commun)"; c2="$(nom Pro)"; c3="$(nom 'a b')"; c4="$(nom perso)"; k4="$(derr)"
check "nom refusé : « commun » réservé, majuscules, espaces, nom déjà pris ; rien n'est poussé" \
  '[ "$c1 $c2 $c3 $c4 $k4" = "400 400 400 409 exists" ] && [ "$(dmain)" = "$before" ]'
cor() { cp_ casquettes/corriger "$(jq -nc --arg b "$b" --arg n "$1" --argjson c "$2" --arg p "$3" --argjson k "$4" '{nom: $n, base: $b, comptes: $c, passerelle: $p, connecteurs: $k}')"; }
c1="$(cor perso '["gitlab-pro"]' "" '[]')"; d1="$(jq -r '.details | join("|")' "$T/ck.body")"
c2="$(cor perso '["github-perso"]' "litellm" '[]')"
c3="$(cor perso '[]' "" '["inconnu"]')"
c4="$(cor perso '["Github Perso"]' "" '[]')"
c5="$(cor perso '["github-perso"]' "github-perso" '[]')"
check "corriger une casquette : un compte n'en a qu'une, la passerelle est l'un de ses comptes, un connecteur déclaré" \
  '[ "$c1 $c2 $c3 $c4" = "409 409 409 400" ] && printf "%s" "$d1" | grep -q "pro"' \
  '[ "$c5" = 200 ] && dshow casquettes.toml | grep -q "^comptes = \[\"github-perso\"\]" && dshow casquettes.toml | grep -q "^passerelle = \"github-perso\""' \
  'dshow casquettes.toml | grep -q "^# Le perso" && dshow casquettes.toml | grep -q "comptes = \[\"gitlab-pro\"\]   # compte du boulot"'
ident() { cp_ casquettes/corriger "$(jq -nc --arg b "$(cbase)" --arg s "$1" '{nom: "perso", base: $b, comptes: ["github-perso"], passerelle: "github-perso", connecteurs: [], symbole: $s, couleur: "laiton"}')"; }
c6="$(ident ■)"; c7="$(ident ★)"
check "corriger son apparence : symbole libre et couleur de la palette, écrits en entier (#236)" \
  '[ "$c6 $c7" = "409 200" ]' 'dshow casquettes.toml | grep -q "^symbole = \"★\"" && dshow casquettes.toml | grep -q "^couleur = \"laiton\""' \
  '[ "$(cg casquettes | jq -r ".palette.symboles[0] + .palette.couleurs[2] + (.casquettes[] | select(.name == \"perso\") | .symbole)")" = "■cyan-vif★" ]'
c1="$(cor perso '["github-perso"]' "github-perso" '[]')"; k1="$(derr)"
check "corriger avec une base périmée : 409 « changed », rien n'est écrit" '[ "$c1 $k1" = "409 changed" ]'
b="$(cbase)"; c1="$(cor perso '["github-perso"]' "github-perso" '[]')"; k1="$(derr)"
check "corriger sans rien changer, avec la base à jour : « unchanged »" '[ "$c1 $k1" = "409 unchanged" ]'
rm_() { cp_ casquettes/retirer "$(jq -nc --arg b "$b" --arg n "$1" --arg c "${2:-$1}" '{nom: $n, base: $b, confirme: $c}')"; }
before="$(dmain)"
c1="$(rm_ pro)"; k1="$(derr)"; d1="$(jq -r '.details | join("|")' "$T/ck.body")"
c2="$(rm_ perso)"; k2="$(derr)"
c3="$(rm_ asso perso)"
check "retirer : une casquette qui porte comptes, connecteurs ou faits est refusée et dit pourquoi ; la confirmation par le nom" \
  '[ "$c1 $k1 $c2 $k2 $c3" = "409 not_empty 409 not_empty 400" ]' 'printf "%s" "$d1" | grep -q "gitlab-pro" && printf "%s" "$d1" | grep -q "memoire/pro"' \
  '[ "$(dmain)" = "$before" ]'
c1="$(rm_ asso)"
check "retirer une casquette vide : sa section part, le reste du fichier est gardé" \
  '[ "$c1" = 200 ] && ! dshow casquettes.toml | grep -q "^\[asso\]" && dshow casquettes.toml | grep -q "^\[perso\]" && dshow casquettes.toml | grep -q "# compte du boulot"'
kb="$(kbase)"; cb="$(cbase)"; before="$(dmain)"
cnx() { jq -nc --arg b "$kb" --arg n "$1" --arg c "$2" --arg p "$3" --argjson cmd "$4" --arg u "$5" --argjson v "$6" --argjson s "$7" \
  '{name: $n, base: $b, casquette: $c, portee: $p, command: $cmd, url: $u, vars: $v, secrets: $s}'; }
c1="$(cp_ connecteurs/creer "$(cnx docs perso local '["npx","-y","docs-mcp"]' "" '{"DOCS_DIR":"/srv/docs"}' '{"DOCS_TOKEN":"mcp-perso-autre"}')")"; d1="$(jq -r '.details | join("|")' "$T/ck.body")"
c2="$(cp_ connecteurs/creer "$(cnx docs perso local '["npx","-y","docs-mcp"]' "" "{\"DOCS_KEY\":\"$FAKE_TOKEN\"}" '{}')")"; k2="$(derr)"; b2="$(cat "$T/ck.body")"
c3="$(cp_ connecteurs/creer "$(cnx docs perso distant '[]' "https://user:pw@docs.example/mcp" '{}' '{}')")"
c4="$(cp_ connecteurs/creer "$(cnx docs perso distant '[]' "" '{}' '{}')")"
c5="$(cp_ connecteurs/creer "$(cnx docs inconnue local '["x"]' "" '{}' '{}')")"
c6="$(cp_ connecteurs/creer "$(cnx docs perso local '[]' "" '{}' '{}')")"
c7="$(cp_ connecteurs/creer "$(cnx gitlab pro local '["x"]' "" '{}' '{}')")"; k7="$(derr)"
check "connecteur refusé : secret mal nommé, secret dans une variable (jamais rendu), adresse à identifiants, champ manquant, casquette inconnue, nom pris" \
  '[ "$c1 $c2 $k2 $c3 $c4 $c5 $c6 $c7 $k7" = "400 409 checks 400 400 400 400 409 exists" ]' 'printf "%s" "$d1" | grep -q "mcp-perso-docs"' \
  '! printf "%s" "$b2" | grep -qF "$FAKE_TOKEN"' '[ "$(dmain)" = "$before" ]'
c1="$(cp_ connecteurs/creer "$(cnx docs perso local '["npx","-y","docs-mcp"]' "" '{"DOCS_DIR":"/srv/docs"}' '{"DOCS_TOKEN":"mcp-perso-docs"}')")"
check "créer un connecteur : bloc ajouté, commentaires gardés, valeurs relues par l'analyseur, aucune valeur de secret" \
  '[ "$c1" = 200 ] && dshow acces/connecteurs.toml | grep -q "^name = \"docs\"" && dshow acces/connecteurs.toml | grep -q "^# Notion : à retirer (#116)"' \
  'dshow acces/connecteurs.toml | grep -q "GITLAB_URL = \"https://gitlab.entreprise.example\" }   # adresse du serveur"' \
  '[ "$(cg connecteurs | jq -r ".connecteurs[] | select(.name == \"docs\") | .casquette, .portee, .cible, (.secrets | join(\",\"))" | paste -sd"|" -)" = "perso|local|npx -y docs-mcp|mcp-perso-docs" ]'
kb="$(kbase)"
c1="$(cp_ connecteurs/corriger "$(cnx docs perso local '["npx","-y","docs-mcp"]' "" '{"DOCS_DIR":"/srv/autre"}' '{"DOCS_TOKEN":"mcp-perso-docs"}')")"
c2="$(cp_ connecteurs/corriger "$(cnx docs perso local '["npx","-y","docs-mcp"]' "" '{"DOCS_DIR":"/srv/autre"}' '{"DOCS_TOKEN":"mcp-perso-docs"}')")"; k2="$(derr)"
kb="$(kbase)"
c3="$(cp_ connecteurs/corriger "$(cnx docs perso local '["npx","-y","docs-mcp"]' "" '{"DOCS_DIR":"/srv/autre"}' '{"DOCS_TOKEN":"mcp-perso-docs"}')")"; k3="$(derr)"
c4="$(cp_ connecteurs/corriger "$(cnx absent perso local '["x"]' "" '{}' '{}')")"
check "corriger un connecteur : la valeur change, 409 si le fichier a bougé, « unchanged » si rien ne change, connecteur inconnu" \
  '[ "$c1 $c2 $k2 $c3 $k3 $c4" = "200 409 changed 409 unchanged 404" ]' 'dshow acces/connecteurs.toml | grep -q "DOCS_DIR = \"/srv/autre\""' \
  'dshow acces/connecteurs.toml | grep -q "^# Connecteurs de test"'
kb="$(kbase)"; cb="$(cbase)"; before="$(dmain)"
rmc() { cp_ connecteurs/retirer "$(jq -nc --arg b "$kb" --arg bc "$cb" --arg n "$1" --arg c "${2:-$1}" '{name: $n, base: $b, base_casquettes: $bc, confirme: $c}')"; }
c1="$(rmc notion gitlab)"; c2="$(rmc absent)"
check "retirer un connecteur : la confirmation par le nom, un connecteur inconnu ; rien n'est poussé" '[ "$c1 $c2" = "400 404" ] && [ "$(dmain)" = "$before" ]'
c1="$(rmc notion)"
check "retirer un connecteur (#116) : sa déclaration et sa mention dans les casquettes partent dans un seul commit, le reste est gardé" \
  '[ "$c1" = 200 ] && [ "$(git --git-dir="$dr" rev-list --count "$before"..main)" = 1 ]' \
  '! dshow acces/connecteurs.toml | grep -q "notion" && dshow acces/connecteurs.toml | grep -q "^name = \"gitlab\""' \
  '! dshow casquettes.toml | grep -q "notion" && dshow casquettes.toml | grep -q "^connecteurs = \[\"gitlab\"\]"' \
  '! dshow acces/connecteurs.toml | grep -q "Notion : à retirer"'
mv "$dr" "$dr.off"
c1="$(cp_ casquettes/creer "$(jq -nc --arg b "$(cbase)" '{nom: "hors", base: $b}')")"; k1="$(derr)"
mv "$dr.off" "$dr"
check "hors ligne : rien n'est écrit" '[ "$c1 $k1" = "502 offline" ] && ! grep -q "^\[hors\]" "$dclone/casquettes.toml"'
ck_stop

journey "Je gère la fraîcheur des skills dans le cockpit : usage, épingler, archiver, restaurer (ADR 0005)"
sv="$T/context-skills.git"; svseed="$T/context-skills-seed"
git init -q --bare -b main "$sv" && git init -q -b main "$svseed"
sg() { git -C "$svseed" -c user.name=t -c user.email=t@t.example "$@"; }
skmd() {  # skmd DOSSIER NOM [ligne d'en-tête…] : une skill dans le dépôt de test
  local d="$svseed/$1" n="$2"; shift 2; mkdir -p "$d"
  { printf -- '---\nname: %s\ndescription: Skill %s de test\n' "$n" "$n"; [ $# = 0 ] || printf '%s\n' "$@"; printf -- '---\nÉtapes.\n'; } > "$d/SKILL.md"
}
printf '# Règles\n' > "$svseed/AGENTS.md"; printf '[pro]\ncomptes = []\n' > "$svseed/casquettes.toml"
skmd skills/pro/vieille vieille "metadata:" "  casquette: pro"
mkdir -p "$svseed/skills/pro/vieille/references"; echo "Détail." > "$svseed/skills/pro/vieille/references/detail.md"
skmd skills/commun/active active
skmd skills/commun/liee liee
skmd skills/commun/rangee rangee
skmd archives/skills/commun/active active
skmd projets/pj/skills/ancre ancre; skmd archives/skills/projet-pj/geree geree
skmd archives/skills/commun/piegee piegee; printf 'Le jeton est %s ici.\n' "$FAKE_TOKEN" >> "$svseed/archives/skills/commun/piegee/SKILL.md"
printf 'Voir [la skill](skills/commun/liee/SKILL.md).\n' > "$svseed/notes.md"
now_="$(date +%s)"; mkdir -p "$svseed/.usage"
for x in "vieille 45" "active 1" "active 3" "active 40" "rangee 90"; do set -- $x; printf '{"skill":"%s","ts":%d}\n' "$1" $((now_ - $2 * 86400)); done > "$svseed/.usage/mac.jsonl"
sdated() {  # sdated JOURS MESSAGE : un commit daté d'il y a JOURS jours
  sg add -A; GIT_AUTHOR_DATE="@$((now_ - $1 * 86400)) +0000" GIT_COMMITTER_DATE="@$((now_ - $1 * 86400)) +0000" sg commit -qm "$2"
}
sdated 200 init
sg mv skills/commun/rangee archives/skills/commun/rangee-2026-01-02; sdated 60 "rangee archivée"
sg push -q "$sv" main
export DOTFILES_COCKPIT_GIT_INCLUDE="$HOME/.config/git/accounts/$acc.gitconfig"
ck_start_at "$sv" skills
unset DOTFILES_COCKPIT_GIT_INCLUDE
smain() { git --git-dir="$sv" rev-parse main; }
sfiles() { git --git-dir="$sv" ls-tree -r --name-only main; }
sshow() { git --git-dir="$sv" show "main:$1"; }
sbase() { cg skills | jq -r --arg n "$1" '.skills[] | select(.name == $n) | .base'; }
abase() { cg skills | jq -r --arg n "$1" '.archives[] | select(.dossier == $n) | .base'; }
sk_() { cg skills | jq -r --arg n "$1" ".skills[] | select(.name == \$n) | $2"; }
check "usages comptés sur 30 jours ; les skills archivées sont listées, un contenu suspect sans sa description" \
  '[ "$(sk_ active .usages)" = 2 ] && [ "$(sk_ vieille .usages)" = 0 ] && [ "$(sk_ vieille .etat)" = a_archiver ]' \
  '[ "$(cg skills | jq -r "[.archives[].dossier] | join(\",\")")" = "commun/active,commun/piegee,commun/rangee-2026-01-02,projet-pj/geree" ]' \
  '[ "$(cg skills | jq -r ".archives[] | select(.dossier == \"commun/rangee-2026-01-02\") | .name")" = rangee ]' \
  '[ "$(cg skills | jq -r ".archives[] | select(.dossier == \"commun/piegee\") | .description, (.masque | length)" | paste -sd"|" -)" = "|1" ]' \
  '! cg skills | grep -qF "$FAKE_TOKEN"'
b="$(sbase vieille)"
check "épingler : metadata.epingle dans SKILL.md, le reste intact, un commit poussé" \
  '[ "$(cp_ skills/epingler "{\"name\":\"vieille\",\"base\":\"$b\",\"epingle\":true}")" = 200 ]' \
  '[ "$(sshow skills/pro/vieille/SKILL.md | sed -n "4,6p" | paste -sd"|" -)" = "metadata:|  epingle: true|  casquette: pro" ]' \
  '[ "$(sk_ vieille .etat)" = epinglee ]' \
  '[ "$(git --git-dir="$sv" log -1 --format=%s main)" = "Cockpit : skill vieille épinglée" ]'
h="$(smain)"
check "SHA périmé, skill épinglée, nom inconnu ou champ manquant : refusé, rien n'est écrit" \
  '[ "$(cp_ skills/archiver "{\"name\":\"vieille\",\"base\":\"$b\"}")" = 409 ] && jq -e ".error == \"changed\"" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/archiver "{\"name\":\"vieille\",\"base\":\"$(sbase vieille)\"}")" = 409 ] && jq -e ".error == \"pinned\"" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/archiver "{\"name\":\"../../etc\",\"base\":\"x\"}")" = 404 ]' \
  '[ "$(cp_ skills/restaurer "{\"dossier\":\"../skills/active\",\"base\":\"x\"}")" = 404 ]' \
  '[ "$(cp_ skills/epingler "{\"name\":\"vieille\",\"base\":\"x\"}")" = 400 ]' \
  '[ "$(smain)" = "$h" ]'
cp_ skills/epingler "{\"name\":\"vieille\",\"base\":\"$(sbase vieille)\",\"epingle\":false}" >/dev/null
check "désépingler : l'en-tête revient à l'identique" \
  '[ "$(sshow skills/pro/vieille/SKILL.md)" = "$(cat "$svseed/skills/pro/vieille/SKILL.md")" ]' \
  '[ "$(sk_ vieille .etat)" = a_archiver ]' \
  '[ "$(git --git-dir="$sv" log -1 --format=%s main)" = "Cockpit : skill vieille désépinglée" ]'
check "archiver : le dossier entier va dans archives/skills/, rien n'est supprimé" \
  '[ "$(cp_ skills/archiver "{\"name\":\"vieille\",\"base\":\"$(sbase vieille)\"}")" = 200 ]' \
  'sfiles | grep -q "^archives/skills/pro/vieille/references/detail.md$" && ! sfiles | grep -q "^skills/pro/vieille/"' \
  '[ -z "$(sk_ vieille .name)" ]'
h="$(smain)"
check "archiver une skill liée depuis le reste du dépôt : refusé (lien cassé), rien n'est écrit" \
  '[ "$(cp_ skills/archiver "{\"name\":\"liee\",\"base\":\"$(sbase liee)\"}")" = 409 ] && jq -e ".error == \"checks\"" "$T/ck.body" >/dev/null' \
  '[ "$(smain)" = "$h" ]'
check "restaurer : retour dans skills/ sous son nom, la fraîcheur repart de zéro malgré un vieil usage (régression)" \
  '[ "$(cp_ skills/restaurer "{\"dossier\":\"pro/vieille\",\"base\":\"$(abase pro/vieille)\"}")" = 200 ]' \
  'sfiles | grep -q "^skills/pro/vieille/references/detail.md$" && ! sfiles | grep -q "^archives/skills/pro/vieille/"' \
  '[ "$(sk_ vieille ".etat, .jours, .jours_usage" | paste -sd" " -)" = "ok 0 45" ]' \
  '[ "$(cp_ skills/restaurer "{\"dossier\":\"commun/rangee-2026-01-02\",\"base\":\"$(abase commun/rangee-2026-01-02)\"}")" = 200 ] && sfiles | grep -q "^skills/commun/rangee/SKILL.md$"' \
  '[ "$(sk_ rangee .etat)" = ok ]' \
  '[ "$(cg skills | jq -r ".archives[] | select(.dossier == \"projet-pj/geree\") | .casquette")" = "projet:pj" ]' \
  '[ "$(cp_ skills/restaurer "{\"dossier\":\"projet-pj/geree\",\"base\":\"$(abase projet-pj/geree)\"}")" = 200 ] && sfiles | grep -q "^projets/pj/skills/geree/SKILL.md$" && ! sfiles | grep -q "^archives/skills/projet-pj/"'
h="$(smain)"
check "restaurer un contenu suspect ou par-dessus une skill existante : refusé, la valeur n'est jamais rendue" \
  '[ "$(cp_ skills/restaurer "{\"dossier\":\"commun/piegee\",\"base\":\"$(abase commun/piegee)\"}")" = 409 ] && jq -e ".error == \"checks\"" "$T/ck.body" >/dev/null' \
  '! grep -qF "$FAKE_TOKEN" "$T/ck.body"' \
  '[ "$(cp_ skills/restaurer "{\"dossier\":\"commun/active\",\"base\":\"$(abase commun/active)\"}")" = 409 ] && jq -e ".error == \"exists\"" "$T/ck.body" >/dev/null' \
  '[ "$(smain)" = "$h" ]' '[ "$(git -C "$T/cockpit-skills/context" status --porcelain | wc -l | tr -d " ")" = 0 ]'
check "portées : une skill de projet est listée avec sa portée, le sélecteur propose commun, les casquettes et les projets, la vue d'un projet donne ce qui y est posé" \
  '[ "$(sk_ ancre ".portee, .projet, .casquette" | paste -sd" " -)" = "projet:pj pj commun" ]' \
  '[ "$(cg skills | jq -r ".portees | join(\",\")")" = "commun,pro,projet:pj" ]' \
  '[ "$(cg skills | jq -r ".suggestions | type")" = array ]' \
  '[ "$(cg "skills?projet=pj" | jq -r "[.skills[] | .name + \":\" + .portee] | sort | join(\",\")")" = "active:commun,ancre:projet:pj,geree:projet:pj,liee:commun,rangee:commun" ]' \
  '[ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/skills?projet=inconnu")" = 404 ]'
h="$(smain)"
check "créer : une skill neuve dans la portée choisie (modèle de la CLI), un commit ; nom invalide, portée ou projet inconnus, doublon, description vide ou contenu suspect : refusé, rien n'est écrit" \
  '[ "$(cp_ skills/creer "{\"name\":\"neuve\",\"description\":\"Quand relire une note\",\"portee\":\"pro\"}")" = 200 ]' \
  '[ "$(sshow skills/pro/neuve/SKILL.md | sed -n "1,5p" | paste -sd"|" -)" = "---|name: neuve|description: Quand relire une note|metadata:|  casquette: pro" ]' \
  '[ "$(git --git-dir="$sv" log -1 --format=%s main)" = "Cockpit : skill neuve ajoutée (pro)" ]' \
  'h2="$(smain)"; [ "$(cp_ skills/creer "{\"name\":\"neuve\",\"description\":\"x\",\"portee\":\"pro\"}")" = 409 ] && jq -e ".error == \"exists\"" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/creer "{\"name\":\"Mauvais Nom\",\"description\":\"x\",\"portee\":\"pro\"}")" = 400 ]' \
  '[ "$(cp_ skills/creer "{\"name\":\"ailleurs\",\"description\":\"x\",\"portee\":\"inconnue\"}")" = 400 ]' \
  '[ "$(cp_ skills/creer "{\"name\":\"ailleurs\",\"description\":\"x\",\"portee\":\"projet:fantome\"}")" = 400 ]' \
  '[ "$(cp_ skills/creer "{\"name\":\"ailleurs\",\"description\":\"   \",\"portee\":\"pro\"}")" = 400 ]' \
  '[ "$(cp_ skills/creer "{\"name\":\"ailleurs\",\"description\":\"jeton $FAKE_TOKEN\",\"portee\":\"commun\"}")" = 409 ] && ! grep -qF "$FAKE_TOKEN" "$T/ck.body"' \
  '[ "$(git --git-dir="$sv" rev-list --count main)" = "$(( $(git --git-dir="$sv" rev-list --count "$h") + 1 ))" ]'
cp_ skills/creer '{"name":"neuve","description":"Version commune","portee":"commun"}' >/dev/null
check "deux skills de même nom dans deux portées : le nom seul est ambigu (409, portées listées), avec la portée l'écriture vise la bonne" \
  '[ "$(cp_ skills/epingler "{\"name\":\"neuve\",\"base\":\"x\",\"epingle\":true}")" = 409 ] && jq -e ".error == \"ambiguous\" and (.details | join(\",\")) == \"commun,pro\"" "$T/ck.body" >/dev/null' \
  '[ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/skills/skill?name=neuve")" = 409 ]' \
  '[ "$(cg "skills/skill?name=neuve&portee=pro" | jq -r .portee)" = pro ]' \
  '[ "$(cp_ skills/epingler "{\"name\":\"neuve\",\"portee\":\"pro\",\"base\":\"$(cg "skills/skill?name=neuve&portee=pro" | jq -r .base)\",\"epingle\":true}")" = 200 ] && sshow skills/pro/neuve/SKILL.md | grep -q "epingle: true" && ! sshow skills/commun/neuve/SKILL.md | grep -q "epingle: true"'
cp_ skills/epingler "{\"name\":\"neuve\",\"portee\":\"pro\",\"base\":\"$(cg "skills/skill?name=neuve&portee=pro" | jq -r .base)\",\"epingle\":false}" >/dev/null
nb() { cg "skills/skill?name=neuve&portee=$1" | jq -r .base; }
check "déplacer : le dossier change de portée (git mv, un commit) ; même portée, destination prise ou base périmée : refusé" \
  '[ "$(cp_ skills/deplacer "{\"name\":\"neuve\",\"portee\":\"pro\",\"base\":\"$(nb pro)\",\"vers\":\"pro\"}")" = 409 ] && jq -e ".error == \"unchanged\"" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/deplacer "{\"name\":\"neuve\",\"portee\":\"pro\",\"base\":\"$(nb pro)\",\"vers\":\"commun\"}")" = 409 ] && jq -e ".error == \"exists\"" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/deplacer "{\"name\":\"neuve\",\"portee\":\"pro\",\"base\":\"x\",\"vers\":\"projet:pj\"}")" = 409 ] && jq -e ".error == \"changed\"" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/deplacer "{\"name\":\"neuve\",\"portee\":\"pro\",\"base\":\"$(nb pro)\",\"vers\":\"projet:pj\"}")" = 200 ]' \
  'sfiles | grep -q "^projets/pj/skills/neuve/SKILL.md$" && ! sfiles | grep -q "^skills/pro/neuve/"' \
  '[ "$(git --git-dir="$sv" log -1 --format=%s main)" = "Cockpit : skill neuve déplacée de pro vers projet:pj" ]'
h="$(smain)"
check "supprimer : seulement sur confirmation du nom, jamais une skill épinglée ; l'historique git la garde" \
  '[ "$(cp_ skills/supprimer "{\"name\":\"neuve\",\"portee\":\"projet:pj\",\"base\":\"$(nb projet:pj)\",\"confirme\":\"autre\"}")" = 400 ] && [ "$(smain)" = "$h" ]' \
  '[ "$(cp_ skills/supprimer "{\"name\":\"neuve\",\"base\":\"$(nb projet:pj)\",\"confirme\":\"neuve\"}")" = 409 ] && jq -e ".error == \"ambiguous\"" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/supprimer "{\"name\":\"neuve\",\"portee\":\"projet:pj\",\"base\":\"$(nb projet:pj)\",\"confirme\":\"neuve\"}")" = 200 ]' \
  '! sfiles | grep -q "^projets/pj/skills/neuve/" && sfiles | grep -q "^skills/commun/neuve/SKILL.md$"' \
  '[ "$(git --git-dir="$sv" log -1 --format=%s main)" = "Cockpit : skill neuve supprimée" ]' \
  '[ "$(cp_ skills/supprimer "{\"dossier\":\"commun/active\",\"archivee\":true,\"base\":\"$(abase commun/active)\",\"confirme\":\"commun/active\"}")" = 200 ] && ! sfiles | grep -q "^archives/skills/commun/active/"'
# Skill adoptée d'un projet : l'écart avec l'original (dans le projet, sur ce Mac), la mise à jour de la copie, le détachement (ADR 0009 § 6)
pjroot="$HOME/pjroot"; oa="$pjroot/.claude/skills/adoptee"; mkdir -p "$oa"; printf -- '---\nname: adoptee\ndescription: Skill adoptee\n---\nEtapes.\n' > "$oa/SKILL.md"
mkdir -p "$HOME/.local/state/dotfiles"; printf '{"pj": "%s"}\n' "$pjroot" > "$HOME/.local/state/dotfiles/projets.json"
emp() { python3 -c "import sys; sys.path.insert(0, sys.argv[1]); import contexte; print(contexte.tree_hash(sys.argv[2]))" "$HOME/.local/lib/dotfiles" "$1"; }
cp_ skills/creer '{"name":"adoptee","description":"Skill adoptee","portee":"projet:pj"}' >/dev/null
adtexte() { printf -- '---\nname: adoptee\ndescription: Skill adoptee\nmetadata:\n  origine: projet\n  source: projet:pj\n  source-chemin: .claude/skills/adoptee\n  source-empreinte: %s\n---\nEtapes.\n' "$1"; }
ab() { cg "skills/skill?name=adoptee&portee=projet:pj" | jq -r .base; }
cp_ skills/corriger "$(jq -n --arg t "$(adtexte "$(emp "$oa")")" --arg b "$(ab)" '{name:"adoptee",portee:"projet:pj",base:$b,texte:$t}')" >/dev/null
ad() { cg skills | jq -r ".skills[] | select(.name == \"adoptee\") | $1"; }
check "écart : une skill adoptée identique à son original est sans écart ; elle porte son projet source, une skill ordinaire n'a rien" \
  '[ "$(ad .ecart)" = identique ] && [ "$(ad .source_projet)" = pj ]' \
  '[ "$(sk_ active .ecart)" = "" ]' \
  '[ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/skills/ecart?name=active")" = 404 ]'
printf 'Étape ajoutée dans le projet.\n' >> "$oa/SKILL.md"
check "écart : le projet a modifié sa skill → signalé hors cache, avec la différence ; rien n'est écrit dans le dépôt" \
  '[ "$(ad .ecart)" = projet_modifie ]' \
  '[ "$(cg "skills/ecart?name=adoptee&portee=projet:pj" | jq -r ".etat + \" \" + (.fichiers | join(\",\"))")" = "projet_modifie SKILL.md" ]' \
  'cg "skills/ecart?name=adoptee&portee=projet:pj" | jq -r .diff | grep -q "^+Étape ajoutée dans le projet"' \
  '! sshow projets/pj/skills/adoptee/SKILL.md | grep -q "Étape ajoutée"'
h="$(smain)"
check "mettre à jour la copie : base périmée refusée ; sinon recopie l'original, un commit, empreinte renouvelée, origine gardée" \
  '[ "$(cp_ skills/synchroniser "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"x\"}")" = 409 ] && jq -e ".error == \"changed\"" "$T/ck.body" >/dev/null && [ "$(smain)" = "$h" ]' \
  '[ "$(cp_ skills/synchroniser "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\"}")" = 200 ]' \
  'sshow projets/pj/skills/adoptee/SKILL.md | grep -q "Étape ajoutée dans le projet" && sshow projets/pj/skills/adoptee/SKILL.md | grep -q "origine: projet"' \
  '[ "$(git --git-dir="$sv" log -1 --format=%s main)" = "Cockpit : skill adoptee mise à jour depuis le projet" ]' \
  '[ "$(ad .ecart)" = identique ]' \
  '[ "$(cp_ skills/synchroniser "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\"}")" = 409 ] && jq -e ".error == \"unchanged\"" "$T/ck.body" >/dev/null'
mkdir -p "$oa/scripts"; printf '#!/bin/sh\necho salut\n' > "$oa/scripts/run.sh"; chmod +x "$oa/scripts/run.sh"
check "mettre à jour la copie : du code qui change exige une relecture déclarée (relu) ; le droit d'exécution suit" \
  '[ "$(cp_ skills/synchroniser "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\"}")" = 409 ] && jq -e ".error == \"review\" and (.details | index(\"scripts/run.sh\"))" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/synchroniser "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\",\"relu\":true}")" = 200 ]' \
  'git --git-dir="$sv" ls-tree main projets/pj/skills/adoptee/scripts/run.sh | grep -q "^100755"'
cp_ skills/corriger "$(jq -n --arg t "$(cg "skills/skill?name=adoptee&portee=projet:pj" | jq -r .texte)"$'\nAjout dans la copie.' --arg b "$(ab)" '{name:"adoptee",portee:"projet:pj",base:$b,texte:$t}')" >/dev/null
printf 'Et dans le projet.\n' >> "$oa/SKILL.md"
check "conflit (la copie et le projet ont changé) : le cockpit ne choisit pas, rien n'est copié ; la CLI montre la différence" \
  '[ "$(ad .ecart)" = conflit ]' \
  'h="$(smain)"; [ "$(cp_ skills/synchroniser "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\"}")" = 409 ] && jq -e ".error == \"drift\"" "$T/ck.body" >/dev/null && [ "$(smain)" = "$h" ]'
mv "$oa" "$oa.parti"
check "original introuvable (projet absent de ce Mac) : un état, pas une erreur ; mettre à jour est refusé" \
  '[ "$(ad .ecart)" = introuvable ] && [ "$(cp_ skills/synchroniser "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\"}")" = 409 ]'
mv "$oa.parti" "$oa"
check "détacher : la copie devient la source (plus de source ni d'empreinte, origine retirée, ancienne source notée) ; un commit ; déjà détachée : refusé" \
  '[ "$(cp_ skills/detacher "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"x\"}")" = 409 ] && jq -e ".error == \"changed\"" "$T/ck.body" >/dev/null' \
  '[ "$(cp_ skills/detacher "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\"}")" = 200 ]' \
  '! sshow projets/pj/skills/adoptee/SKILL.md | grep -Eq "^  (source|source-empreinte|source-chemin|origine):" && sshow projets/pj/skills/adoptee/SKILL.md | grep -q "ancienne-source: projet:pj"' \
  '[ "$(git --git-dir="$sv" log -1 --format=%s main)" = "Cockpit : skill adoptee détachée de son projet" ]' \
  '[ "$(ad .ecart)" = "" ]' \
  '[ "$(cp_ skills/detacher "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\"}")" = 409 ] && jq -e ".error == \"not_adopted\"" "$T/ck.body" >/dev/null'
cp_ skills/supprimer "{\"name\":\"adoptee\",\"portee\":\"projet:pj\",\"base\":\"$(ab)\",\"confirme\":\"adoptee\"}" >/dev/null
rm -rf "$pjroot" "$HOME/.local/state/dotfiles/projets.json"
# Les skills posées à la main sur le Mac : lecture seule, le nom et le dossier, jamais le contenu ; un lien posé par apply n'en est pas une
mkdir -p "$HOME/.claude/skills/posee-a-la-main" "$HOME/.agents/skills/deja-liee"
printf -- '---\nname: posee-a-la-main\ndescription: SECRET-DE-TEST\n---\n' > "$HOME/.claude/skills/posee-a-la-main/SKILL.md"
printf -- '---\nname: deja-liee\ndescription: x\n---\n' > "$HOME/.agents/skills/deja-liee/SKILL.md"
mkdir -p "$HOME/.local/state/dotfiles"; printf '{"links": {"%s": "x"}}' "$HOME/.agents/skills/deja-liee" > "$HOME/.local/state/dotfiles/skills-manifest.json"
check "skills/non-gerees : les skills posées à la main, en lecture seule ; celles que dotfiles a liées n'y sont pas" \
  '[ "$(ck -H "Authorization: Bearer $CK_TOK" "$CK_API/skills/non-gerees")" = 200 ] && jq -e "([.skills[] | select(.name == \"posee-a-la-main\")] | .[0].dossier) == \"~/.claude/skills\" and ([.skills[].name] | index(\"deja-liee\") == null)" "$T/ck.body" >/dev/null' \
  '! grep -q "SECRET-DE-TEST" "$T/ck.body" && [ "$(ck -X POST -H "Authorization: Bearer $CK_TOK" "$CK_API/skills/non-gerees")" != 200 ]'
rm -rf "$HOME/.claude/skills/posee-a-la-main" "$HOME/.agents/skills/deja-liee" "$HOME/.local/state/dotfiles/skills-manifest.json"
ck_stop

journey "Je retire le module brain : le cockpit, qui en dépend, part avec"
out="$(dotfiles module remove brain 2>&1 </dev/null)"
check "le cockpit demande brain : retirer brain le retire aussi (interface supprimée, clone gardé)" \
  'has "$out" "cockpit"' 'grep -q "^cockpit = false" "$cfg"' '[ ! -e "$cui" ] && [ -d "$cclone/.git" ]'
}


# ═══ Interface du cockpit, dans un vrai navigateur ═══
# Outils facultatifs, pris chez l'appelant : node, l'esbuild de cockpit/ui, playwright-core (tests/ui) et un navigateur
# (Chromium de Playwright ou Chrome). Il en manque un : la partie est sautée, et le bilan le dit.
skip_ui() { echo "  SAUTÉ interface : $1"; echo "@@SKIP interface : $1"; }
