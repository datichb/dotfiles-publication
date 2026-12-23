# shellcheck shell=bash
# dotfiles : le reste (bench, doctor, clone, move…).
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── cache-test ───────────────────────────────────────────────────────────────
# cache_call COMPTE URL FICHIER — envoie la requête (clé par stdin, jamais en
# argument) ; affiche « entrée écrits lus », ou le début de la réponse en cas d'erreur.
cache_call() {
  local out
  out="$(kc_get "$1" | awk '{ print "Authorization: Bearer " $0 }' \
    | curl -s --max-time 60 -H @- -H 'Content-Type: application/json' \
        --data @"$3" "$2/v1/chat/completions" 2>/dev/null)" || { printf 'passerelle injoignable'; return 1; }
  printf '%s' "$out" | jq -r '.usage | select(. != null)
    | "\(.prompt_tokens // 0) \(.cache_creation_input_tokens // 0) \(.prompt_tokens_details.cached_tokens // .cache_read_input_tokens // 0)"' \
    2>/dev/null | grep . || { printf '%s' "$out" | head -c 300; return 1; }
}

# Envoie deux fois la même longue requête, marquée pour le cache comme le fait
# opencode avec « cache on » (cache_control), et lit les tokens lus en cache.
cmd_cache_test() {
  local model="${1:-}" line account url body r1 r2 p1 w1 c1 p2 w2 c2
  account="$(gateway_resolve opencode)" || exit 1
  [ "$(account_field "$account" 2)" = litellm ] \
    || die "cache-test : le compte utilisé ici pour opencode ($account) n'est pas un compte LiteLLM"
  url="$(account_field "$account" 8)"
  valid_url "$url" || die "Adresse de $account refusée ($url) : $(url_problem "$url") → dotfiles set account $account url https://…"
  if [ -z "$model" ]; then
    model="$(account_field "$account" 14)"
    if [ -z "$model" ]; then model="$(account_field "$account" 13)"; model="${model%%,*}"; fi
  fi
  [ -n "$model" ] && valid_model "$model" || die "Modèle invalide : ${model:-(aucun)}"
  kc_get "$account" >/dev/null || die "Clé « $account » introuvable ou trousseau verrouillé (→ secret unlock)"

  body="$(mktemp)"; trap 'rm -f "$body"' EXIT
  # ~8 000 tokens, au-dessus du minimum de mise en cache des modèles Claude. Le
  # préfixe unique garantit un 1er appel qui écrit le cache et un 2e qui le lit.
  # shellcheck disable=SC2046
  jq -n --arg model "$model" --arg nonce "$(date +%s)-$$-$RANDOM" \
    --arg fill "$(printf 'Texte de remplissage %d pour vérifier le cache de prompt. ' $(seq 1 600))" '
    {model: $model, max_tokens: 1,
     messages: [
       {role: "system", content: [{type: "text", text: ("Test " + $nonce + ". " + $fill),
                                   cache_control: {type: "ephemeral"}}]},
       {role: "user", content: "Réponds OK."}]}' > "$body"

  info "Test du cache : $model via $url (2 appels, ~16 000 tokens d'entrée au total)"
  r1="$(cache_call "$account" "$url" "$body")" || die "1er appel refusé : $r1"
  r2="$(cache_call "$account" "$url" "$body")" || die "2e appel refusé : $r2"
  read -r p1 w1 c1 <<<"$r1"
  read -r p2 w2 c2 <<<"$r2"
  info "  1er appel : $p1 tokens d'entrée, $w1 écrits en cache, $c1 lus"
  info "  2e appel  : $p2 tokens d'entrée, $w2 écrits en cache, $c2 lus"
  if [ "${c2:-0}" -gt 0 ] 2>/dev/null; then
    ok "Le cache fonctionne : $(( c2 * 100 / (p2 > 0 ? p2 : 1) )) % de la 2e requête lus en cache"
    info "  Pour opencode : dotfiles set tool opencode cache on"
  else
    warn "Aucun token lu en cache : la passerelle ou le modèle $model ne l'applique pas (à voir avec l'administrateur de la passerelle)"
    return 1
  fi
}

cmd_tool_remove() {
  local key t="${1:-}"
  if [ -z "$t" ]; then
    # shellcheck disable=SC2046
    interactive && [ -n "$(toml_tools)" ] && choose t "Outil IA à retirer" $(toml_tools | cut -f1) || die "Usage : dotfiles tool remove <outil>"
  fi
  key="$(tool_key "$t")" || die "Outil inconnu : $t"
  toml_tools | awk -F'\t' -v k="$key" '$1 == k { f = 1 } END { exit !f }' || die "$(tool_label "$key") n'est pas configuré"
  toml_remove_block tools "$key"
  ok "$(tool_label "$key") retiré (le programme reste installé ; ses réglages ne sont pas effacés)"
  dotfiles_apply
}

# ── Divers ───────────────────────────────────────────────────────────────────
cmd_which() {
  local type="" host="" caller=0 m
  while [ $# -gt 0 ]; do
    case "$1" in
      --type) need_arg "$1" "$@"; type="$2"; shift 2 ;;
      --host) need_arg "$1" "$@"; host="$2"; shift 2 ;;
      --caller) caller=1; shift ;;
      *) die "Option inconnue : $1" ;;
    esac
  done
  if [ "$caller" = 1 ]; then
    # Selon l'appelant : un agent IA reçoit son compte agent s'il en a un (code 2 : compte agent inutilisable)
    m="$(resolve_account "$type" "$host")" || return 0
    m="$(swap_for_agent "$m")" || return 2
    printf '%s\n' "$m" | cut -f1,3
    return 0
  fi
  resolve_account "$type" "$host" | cut -f1,3
}

# check_token NOM TYPE HÔTE URL — interroge le service avec le jeton (passé par stdin)
# Affiche un verdict ; ne révèle jamais le jeton.
# check_token_host NOM TYPE HÔTE — expiration et droits lus chez l'hébergeur (#207) : la date
# notée à la main est corrigée si elle diffère ; des droits larges sont signalés.
check_token_host() {
  local name="$1" type="$2" host="$3" hi hexp hscopes known wide
  case "$type" in github|gitlab) ;; *) return 0 ;; esac
  hi="$(kc_get "$name" | token_host_info "$type" "$host")" || return 0
  hexp="${hi%%	*}"; hscopes="${hi#*	}"; known="$(expiry_get "$name")"
  if [ -n "$hexp" ] && [ "$hexp" != "${known:-none}" ]; then
    expiry_set "$name" "$hexp"
    warn "$name : expiration notée ${known:-(aucune)}, ${host:-github.com} dit $hexp → corrigée"
  fi
  wide="$(wide_scopes "$type" "$hscopes")"
  [ -z "$wide" ] || info "  ${C_Y}!${C_Z} $name : droits plus larges que ce dont git a besoin ($wide)  ${C_D}(glab et certains connecteurs demandent api ; pour les agents, un jeton réduit : dotfiles account agent $(secret_base "$name"))${C_Z}"
}

check_token() {
  local name="$1" type="$2" host="$3" url="$4" endpoint hdr code
  case "$type" in
    github)
      if [ -z "$host" ] || [ "$host" = github.com ]; then endpoint="https://api.github.com/user"
      else endpoint="https://$host/api/v3/user"; fi
      hdr="Authorization: Bearer " ;;
    gitlab)  endpoint="https://$host/api/v4/personal_access_tokens/self"; hdr="PRIVATE-TOKEN: " ;;
    litellm) endpoint="$url/v1/models"; hdr="Authorization: Bearer " ;;
    ghcr)
      # Un jeton classic annonce ses droits (en-tête X-OAuth-Scopes) : read:packages est requis
      local head scopes
      head="$(kc_get "$name" | awk '{ print "Authorization: Bearer " $0 }' \
        | curl -s -o /dev/null -D - --max-time 5 -H @- "https://api.github.com/user" 2>/dev/null)"
      code="$(printf '%s' "$head" | tr -d '\r' | awk 'NR == 1 { print $2 }')"
      scopes="$(printf '%s' "$head" | tr -d '\r' | awk -F': ' 'tolower($1) == "x-oauth-scopes" { print $2 }')"
      case "$code" in
        200) case ", $scopes," in
               *", read:packages,"*|*", write:packages,"*) ok "$name : jeton accepté (read:packages)" ;;
               *) warn "$name : jeton accepté mais sans read:packages (droits : ${scopes:-aucun, jeton fine-grained ?}) → crée un jeton classic" ;;
             esac ;;
        401) warn "$name : jeton REFUSÉ (incorrect, expiré ou révoqué) → secret set $name" ;;
        "") warn "$name : GitHub injoignable" ;;
        *) token_http_other "$name" "$code" "https://api.github.com/user" ;;
      esac
      return 0 ;;
    *) ok "$name : jeton présent (non vérifiable en ligne)"; return 0 ;;
  esac
  code="$(kc_get "$name" | awk -v h="$hdr" '{ print h $0 }' \
    | curl -s -o /dev/null -w '%{http_code}' --max-time 5 -H @- "$endpoint" 2>/dev/null)"
  case "$code" in
    200) ok "$name : jeton accepté"; check_token_host "$name" "$type" "$host" ;;
    401) warn "$name : jeton REFUSÉ (incorrect, expiré ou révoqué) → secret set $name" ;;
    403) ok "$name : jeton reconnu (droits API limités : normal pour un jeton réservé à git)" ;;
    000|"") warn "$name : service injoignable ($endpoint)" ;;
    *) token_http_other "$name" "$code" "$endpoint" ;;
  esac
}
# token_http_other NOM CODE ADRESSE — une réponse qui ne dit rien du jeton : la nommer pour ce qu'elle est
token_http_other() {
  case "$2" in
    5??) warn "$1 : serveur en erreur ($2) sur ${3%%/api/*} : le jeton n'est pas en cause (réseau, VPN ou panne du serveur) → réessaie plus tard" ;;
    30?) warn "$1 : redirigé ($2) par ${3%%/api/*}, souvent vers une page de connexion (réseau privé, VPN) : le jeton n'a pas pu être vérifié" ;;
    *) warn "$1 : réponse inattendue ($2) de $3" ;;
  esac
}

# Connecteurs partagés (acces/connecteurs.toml) : déclarés mais refusés, secrets absents
# de ce Mac, connecteurs « compte » à brancher dans l'appli, déclaration pas encore appliquée.
doctor_connecteurs() {
  local st="$HOME/.config/dotfiles/state.json" f n why c p secs x
  f="$(brain_repo)/acces/connecteurs.toml"
  jq -r '(.mcp_shared // [])[] | select(type == "object") | [.name // "", (.casquette // "commun"), (.portee // (if (.url // "") != "" then "distant" else "local" end)), ((.secrets // {} | to_entries | map(.value)) + [.secret // empty] | join(","))] | join("\u001f")' "$st" |
  while IFS="$(printf '\037')" read -r n c p secs; do
    if [ "$p" = compte ]; then info "  $n ($c) : à connecter dans l'appli Claude (rien n'est généré)"; continue; fi
    for x in $(printf '%s' "$secs" | tr ',' ' '); do
      if kc_get "$x" >/dev/null 2>&1; then ok "$n : secret $x"; else warn "$n : secret $x absent de ce Mac → secret set $x"; fi
    done
    [ -n "$secs" ] || ok "$n ($c, $p)"
  done
  mcp_shared_problems "$st" | while IFS="$(printf '\t')" read -r n why; do warn "$n : refusé — $why"; done
  [ -f "$f" ] && [ "$(brain_acces_stamp)" != "$(cat "$DOTFILES_STATE_DIR/brain-acces.stamp" 2>/dev/null)" ] \
    && warn "connecteurs.toml ou casquettes.toml a changé depuis la dernière génération → dotfiles regen"
  return 0
}

cmd_doctor() {
  local wf n json=0 check=0 a
  for a in "$@"; do case "$a" in --json) json=1 ;; --check) check=1 ;; --rapport) doctor_report; return ;; *) die "Usage : dotfiles doctor [--json] [--check] | doctor --rapport" ;; esac; done
  wf="$(mktemp)"; export DOTFILES_WARN_FILE="$wf" DOTFILES_IND="    "
  if [ $json = 1 ]; then
    ( set_colors 9; _doctor_run ) >/dev/null 2>&1
    n="$(grep -c . "$wf")"
    jq -Rn --argjson n "$n" '{ok: ($n == 0), points: $n, warnings: [inputs | select(. != "")]}' < "$wf"
    rm -f "$wf"; unset DOTFILES_WARN_FILE DOTFILES_IND
    [ $check = 1 ] && [ "$n" -gt 0 ] && return 2; return 0
  fi
  printf '  %s%sDiagnostic de dotfiles%s\n' "$C_B" "$C_C" "$C_Z"
  _doctor_run
  n="$(grep -c . "$wf")"; rm -f "$wf"; unset DOTFILES_WARN_FILE DOTFILES_IND
  printf '\n'
  # Même verdict que status (les avertissements de doctor vont sur la sortie d'erreur : on les compte)
  if [ "$n" = 0 ]; then printf '  %s%s✓ Rien à faire%s\n' "$C_G" "$C_B" "$C_Z"
  else printf '  %s%s⚠ %s à regarder%s\n' "$C_Y" "$C_B" "$(pl "$n" point points)" "$C_Z"; fi
  printf '  %sdoctor vérifie dotfiles ; pour l’état de ce Mac (paquets, jetons qui expirent, espace, mises à jour) : dotfiles status%s\n' "$C_D" "$C_Z"
  [ $check = 1 ] && [ "$n" -gt 0 ] && return 2; return 0
}
# doctor --rapport (#223) : un diagnostic à coller dans une issue. Comptes, logins, emails, noms, hôtes
# internes, casquettes et chemin personnel sont masqués ; un texte qui ressemble à un jeton bloque tout.
doctor_report() {
  local wf raw head masks out n=0 t v line
  wf="$(mktemp)"; masks="$(mktemp)"
  raw="$(export DOTFILES_WARN_FILE="$wf" DOTFILES_IND="    "; set_colors 9; _doctor_run 2>&1)"
  n="$(grep -c . "$wf")"; rm -f "$wf"
  head="- dotfiles : $(dotfiles_version) (dépôt : $(repo_version))
- macOS $(sw_vers -productVersion 2>/dev/null || uname -r) ($(uname -m)), shell $(basename "${SHELL:-?}")"
  line=""
  for t in git zsh chezmoi jq brew starship mise python3 opencode claude; do
    command -v "$t" >/dev/null 2>&1 || continue
    v="$(version_of "$t")"; line="$line${line:+, }$t ${v:-?}"
  done
  [ ! -x /bin/bash ] || line="$line, /bin/bash $(version_of /bin/bash)"
  head="$head
- Outils : $line
- Modules : brain $(brain_enabled && echo oui || echo non), cockpit $(cockpit_enabled && echo oui || echo non)
- Comptes : $(toml_accounts | cut -f2 | sort | uniq -c | awk '{ printf "%s%s %s", (NR > 1 ? ", " : ""), $1, $2 }')$( [ -n "$(toml_accounts)" ] || echo aucun)
- Outils IA : $(toml_tools | cut -f1 | paste -sd, - | sed 's/,/, /g')$( [ -n "$(toml_tools)" ] || echo aucun) ; casquettes : $(casquette_names | grep -c .)
- doctor : $(pl "$n" point points) à regarder"
  # Ce qu'on masque, du plus long au plus court (un login contenu dans un nom de compte reste masqué)
  {
    printf '%s\t~\n' "$HOME"
    toml_accounts | awk -F'\t' '
      $1 != $2 { n[$2]++; print $1 "\t<" $2 "-" n[$2] ">" }   # un compte nommé comme son type ne dit rien
      $4 != "" { print $4 "\t<login>" }
      $6 != "" { print $6 "\t<nom>" }
      $3 != "" && $3 != "github.com" && $3 != "gitlab.com" { print $3 "\t<hôte>" }
      $8 != "" { u = $8; sub(/^[a-z]+:\/\//, "", u); sub(/[\/:].*/, "", u); if (u != "") print u "\t<hôte>" }'
    casquette_names | awk '$0 != "commun" && $0 != "perso" && $0 != "pro" { print $0 "\t<casquette-" ++n ">" }'
    [ -z "${USER:-}" ] || printf '%s\t<moi>\n' "$USER"
  } | awk -F'\t' 'length($1) > 2 { print length($1) "\t" $0 }' | sort -t"$(printf '\t')" -k1,1nr | cut -f2- > "$masks"
  out="$(printf '## dotfiles doctor --rapport\n\n%s\n\n```text\n%s\n```\n' "$head" "$raw" \
    | perl -e 'open(M, "<", $ARGV[0]) or die; my @m = map { chomp; [split /\t/, $_, 2] } <M>; shift @ARGV;
               while (my $l = <STDIN>) { for my $p (@m) { $l =~ s/\Q$p->[0]\E/$p->[1]/g }
                 $l =~ s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g; print $l }' "$masks")"
  rm -f "$masks"
  if printf '%s\n' "$out" | grep -Eq "$SECRET_PATTERN"; then
    die "Rapport non affiché : il contient un texte qui ressemble à un jeton. Lance dotfiles doctor et regarde la ligne en cause"
  fi
  printf '%s\n' "$out"
  info "" >&2; info "  ${C_D}Comptes, logins, emails, noms, hôtes internes et chemins masqués. Relis avant de coller ; pour copier : dotfiles doctor --rapport | pbcopy${C_Z}" >&2
}
_doctor_run() {
  section "Version"
  local dv rv; dv="$(dotfiles_version)"; rv="$(repo_version)"
  if [ -n "$rv" ] && [ "$dv" != "$rv" ]; then warn "Installée : $dv, $(repo_brew && echo "copie de Homebrew" || echo dépôt) : $rv → dotfiles update"
  elif repo_brew; then ok "$dv (Homebrew)"
  else ok "$dv"; fi
  if dotfiles_tampered; then
    warn "Commandes ou bibliothèque de dotfiles différentes du dépôt (modifiées à la main ou par un agent, ou dépôt pas encore appliqué) → chezmoi diff ~/.local/bin ~/.local/lib/dotfiles, puis chezmoi apply"
  else ok "Commandes et bibliothèque conformes au dépôt"; fi
  local srows; srows="$(toml_accounts | awk -F'\t' '$12 == "on" { print $1 }')"
  if [ -n "$srows" ]; then
    section "Signature des commits"
    local sn sk tf
    for sn in $srows; do
      sk="$(sign_key "$sn")"
      if [ ! -f "$sk" ]; then warn "$sn : clé absente sur ce Mac → dotfiles sign on $sn"; continue; fi
      tf="$(mktemp)"; echo dotfiles > "$tf"
      if "$HOME/.local/bin/dotfiles-ssh-sign" -Y sign -n git -f "$sk" "$tf" >/dev/null 2>&1 && [ -s "$tf.sig" ]; then ok "$sn : signature opérationnelle"
      else warn "$sn : signature impossible (trousseau verrouillé ? → secret unlock)"; fi
      rm -f "$tf" "$tf.sig"
    done
  fi
  section "Trousseau"
  if kc_exists; then ok "$DOTFILES_KEYCHAIN présent"
  elif casquettes_active; then ok "Un trousseau par casquette (voir plus bas)"
  else warn "$DOTFILES_KEYCHAIN absent → secret init"; fi
  section "Comptes"
  local rows; rows="$(toml_accounts)"
  if [ -z "$rows" ]; then info "  Aucun compte"; else
    printf '%s\n' "$rows" | while IFS= read -r line; do
      local n t h u
      n="$(printf '%s' "$line" | cut -f1)"; t="$(printf '%s' "$line" | cut -f2)"
      h="$(printf '%s' "$line" | cut -f3)"; u="$(printf '%s' "$line" | cut -f8)"
      if [ "$t" = litellm ] && ! valid_url "$u"; then warn "$n : adresse refusée ($u), clé non envoyée : $(url_problem "$u") → dotfiles set account $n url https://…"; continue; fi
      if ! kc_get "$n" >/dev/null; then warn "$n : jeton absent ou trousseau verrouillé → secret set $n"; continue; fi
      check_token "$n" "$t" "$h" "$u"
    done
  fi
  if [ -n "$(toml_tools)" ]; then
    section "Comptes IA"
    local gd gn; gd="$(data_get gateway_default)"
    if [ -n "$gd" ] && [ -z "$(gateway_type "$gd")" ]; then warn "Compte IA par défaut « $gd » introuvable → dotfiles ia default <compte>"; fi
    if toml_tools | awk -F'\t' '$1 == "opencode" { f = 1 } END { exit !f }'; then
      for gn in $(toml_accounts | awk -F'\t' '$2 == "litellm" && $13 == "" { print $1 }'); do
        warn "$gn : aucun modèle déclaré, opencode ne démarrera pas avec ce compte → dotfiles set account $gn models …"
      done
    fi
    for gn in claude-code opencode; do
      toml_tools | awk -F'\t' -v k="${gn//-/_}" '$1 == k { f = 1 } END { exit !f }' || continue
      gd="$(gateway_resolve "$gn" 2>&1)" && ok "$gn : compte utilisé ici → $gd" || info "  $gn : aucun compte autorisé dans ce dossier (dotfiles ia)"
    done
  fi
  section "Outils"
  local b present=""
  for b in git chezmoi jq gh glab gitleaks delta mise starship fzf zoxide; do
    case "$b" in
      gh|glab)   # l'enveloppe de dotfiles répond toujours : on contrôle le vrai programme, et qu'elle passe en premier
        if ! forge_real "$b" >/dev/null; then warn "$b absent → dotfiles app sync"; continue; fi
        present="$present${present:+ · }$b"
        [ "$(command -v "$b")" = "$HOME/.local/bin/$b" ] || warn "$b : l'enveloppe de dotfiles ne passe pas en premier dans le PATH ($(command -v "$b")) : ~/.local/bin doit précéder les autres dossiers (voir ~/.zshrc)" ;;
      *) if command -v "$b" >/dev/null 2>&1; then present="$present${present:+ · }$b"; else warn "$b absent → dotfiles app sync"; fi ;;
    esac
  done
  for b in $(toml_runtimes | cut -f1); do
    local rtbin; rtbin="$(runtime_field "$b" 5)"; [ -n "$rtbin" ] || rtbin="$b"
    if command -v "$rtbin" >/dev/null 2>&1; then present="$present${present:+ · }$b"; else warn "$b configuré mais absent → mise install"; fi
  done
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    b="$(tool_bin "$k")"
    if command -v "$b" >/dev/null 2>&1; then present="$present${present:+ · }$b"; else warn "$b configuré mais non installé"; fi
  done <<EOF_TOOLS
$(toml_tools | cut -f1)
EOF_TOOLS
  [ -z "$present" ] || ok "En place : $present"
  # Versions minimales : un outil trop ancien ignorerait en silence ce que dotfiles écrit pour lui
  local mb mv mp mr cv
  while IFS='|' read -r mb mv mp mr; do
    [ -n "$mb" ] && command -v "$mb" >/dev/null 2>&1 || continue
    cv="$(version_of "$mb")"
    if [ -z "$cv" ]; then info "  $mb : version illisible ($mb --version), minimum demandé $mv"
    elif version_lt "$cv" "$mv"; then warn "$mb $cv : dotfiles demande $mv pour $mr → dotfiles upgrade $mp"; fi
  done <<EOF_MIN
$DOTFILES_MIN_VERSIONS
EOF_MIN
  if toml_accounts | cut -f2 | grep -qx ghcr; then
    section "Docker"
    local hh
    for hh in $(toml_accounts | awk -F'\t' '$2 == "ghcr" { print $3 }' | sort -u); do
      if [ "$(jq -r --arg h "$hh" '.credHelpers[$h] // ""' "$HOME/.docker/config.json" 2>/dev/null)" = dotfiles ]; then ok "$hh : jetons fournis par dotfiles"
      else warn "$hh : ~/.docker/config.json ne passe pas par dotfiles → dotfiles regen"; fi
    done
    command -v docker >/dev/null 2>&1 || warn "docker absent (Docker Desktop, OrbStack ou colima)"
  fi
  section "Git"
  local h; h="$(git config --global --get-all credential.helper 2>/dev/null | tail -1)"
  case "$h" in *dotfiles-git-credential*) ok "Helper d'identifiants : dotfiles-git-credential" ;; *) warn "Helper d'identifiants inattendu : ${h:-aucun}" ;; esac
  local hs hp inact; hs="$(hooks_scan)"
  hp="$(printf '%s\n' "$hs" | awk -F'\t' '$2 == "masque" || $2 == "sans-pre-commit" { print $1 "\t" $3 "\t" $2 }')"
  if [ -n "$hp" ]; then
    warn "gitleaks ne tourne pas dans $(pl "$(printf '%s\n' "$hp" | grep -c .)" dépôt dépôts) : leur core.hooksPath local (husky…) masque les hooks de dotfiles → docs/depannage.md (Hooks git)"
    printf '%s\n' "$hp" | while IFS="$(printf '\t')" read -r d p st; do
      if [ "$st" = sans-pre-commit ]; then info "    $d  ${C_D}(husky sans .husky/pre-commit : rien ne tourne au commit)${C_Z}"
      else info "    $d  ${C_D}(core.hooksPath = $p)${C_Z}"; fi
    done
  else ok "Hooks de dotfiles (gitleaks) actifs dans les dépôts de ~/workspace"; fi
  inact="$(printf '%s\n' "$hs" | awk -F'\t' '$2 == "inactif" { print $1 }')"
  if [ -n "$inact" ]; then
    info "  ${C_Y}!${C_Z} Hooks husky inactifs sur ce Mac (jamais activés : npm install fait ailleurs ?) :"
    printf '%s\n' "$inact" | while IFS= read -r d; do info "    $d  ${C_D}→ dotfiles hooks activer $d${C_Z}"; done
  fi
  local an noagent="" old=""
  for an in $(toml_accounts | awk -F'\t' '$2 == "github" || $2 == "gitlab" { print $1 }'); do
    if [ -n "$(account_agent_account "$an")" ]; then old="$old${old:+, }$an"
    elif ! account_has_agent "$an"; then noagent="$noagent${noagent:+, }$an"; fi
  done
  if [ -n "$(toml_tools)" ] || [ -n "$old" ]; then
    section "Agents IA"
    [ -z "$old" ] || warn "$old : encore un compte agent séparé (ancien format, avant l'ADR 0016) → dotfiles account agent <compte> le convertit en jeton des agents de ce compte"
    if [ -n "$noagent" ]; then
      info "  ${C_Y}!${C_Z} Les agents utilisent le jeton complet de : $noagent  ${C_D}(un jeton réduit, lecture seule ou limité à quelques dépôts : dotfiles account agent <compte>)${C_Z}"
    elif [ -z "$old" ]; then ok "Chaque compte git a un jeton pour ses agents (réduit)"; fi
  fi
  if cockpit_enabled; then
    section "Module cockpit"
    [ -f "$COCKPIT_UI/index.html" ] && [ -f "$COCKPIT_UI/app.js" ] && ok "Interface compilée : $COCKPIT_UI" \
      || warn "Interface absente → dotfiles module add cockpit"
    command -v python3 >/dev/null 2>&1 && ok "Serveur : python3, port ${C_D}$(data_get cockpit_port | sed 's/^$/8731/')${C_Z}" || warn "python3 absent (xcode-select --install)"
  fi
  if brain_enabled; then
    section "Module brain"
    brain_run status 2>&1
    if casquettes_active; then
      section "Casquettes"
      brain_casq_run casquette check 2>&1
      local c n left=""
      for c in $(casquette_names) commun; do
        kc_exists "$(kc_file "$c")" && ok "Trousseau secrets-$c" || warn "Trousseau secrets-$c absent → secret init $c"
      done
      if kc_exists; then
        for n in $(toml_accounts | cut -f1); do _kc_get_in "$DOTFILES_KEYCHAIN" "$n" >/dev/null 2>&1 && left="$left $n"; done
        [ -z "$left" ] || warn "Encore dans ${DOTFILES_KEYCHAIN%.keychain-db} :$left → secret migrate"
      fi
    fi
  fi
  if brain_enabled && [ -f "$HOME/.config/dotfiles/state.json" ] && jq -e '(.mcp_shared // []) | length > 0' "$HOME/.config/dotfiles/state.json" >/dev/null 2>&1; then
    section "Connecteurs partagés"
    doctor_connecteurs
  fi
}

# Temps moyen (ms) de 10 démarrages de `zsh -i -c exit`, dans l'environnement courant.
# C'est le temps jusqu'au prompt : les plugins différés n'y sont pas comptés.
# bench_ms [COMMANDE] : moyenne en ms de DOTFILES_BENCH_RUNS (10) lancements de « zsh -i -c COMMANDE »
bench_ms() {
  BENCH_CMD="${1:-exit}" BENCH_RUNS="${DOTFILES_BENCH_RUNS:-10}" zsh -fc 'zmodload zsh/datetime; s=$EPOCHREALTIME
    repeat $BENCH_RUNS zsh -i -c "$BENCH_CMD" >/dev/null 2>&1
    printf "%.0f" $(( (EPOCHREALTIME - s) * 1000 / BENCH_RUNS ))'
}
# Ce qu'on ressent : le premier prompt (hooks precmd, invite starship calculée) et les plugins
# de saisie, que ~/.zshrc charge juste après le prompt (#193)
BENCH_PROMPT='for f in $precmd_functions; do $f; done; print -rP -- "$PROMPT$RPROMPT"; (( $+functions[_dotfiles_load_plugins] )) && _dotfiles_load_plugins; exit 0' 

# Détail : zprof chargé avant ~/.zshenv (ZDOTDIR provisoire qui rend la main au vrai), plugins de saisie compris
bench_detail() {
  local d; d="$(mktemp -d)"
  printf 'zmodload zsh/zprof\nZDOTDIR=$HOME\n[[ -r $HOME/.zshenv ]] && source $HOME/.zshenv\n' > "$d/.zshenv"
  ZDOTDIR="$d" zsh -i -c '(( $+functions[_dotfiles_load_plugins] )) && _dotfiles_load_plugins; zprof' 2>/dev/null \
    | awk 'NR > 2 && /^ *[0-9]+\)/ { printf "    %-28s %6.1f ms\n", $NF, $3; if (++n == 8) exit }'
  rm -rf "$d"
  # Chaque plugin de saisie seul, dans un zsh nu : ce que coûte son chargement
  local prefix="${HOMEBREW_PREFIX:-}"
  [ -n "$prefix" ] || prefix="$(brew --prefix 2>/dev/null)" || prefix=""
  [ -n "$prefix" ] || return 0
  # Mesurés comme ~/.zshrc les charge : copie précompilée du cache (_dotfiles_plugin), dossier de travail réglé
  local h; h="$(mktemp -d)"
  { echo 'setopt extended_glob'; echo "ZCACHE=\${XDG_CACHE_HOME:-\$HOME/.cache}/zsh"; echo 'FAST_WORK_DIR=${XDG_CACHE_HOME:-$HOME/.cache}/fsh'
    sed -n '/^_dotfiles_plugin() {/,/^}/p' "$HOME/.zshrc"; } > "$h/aide.zsh"
  info ""; info "  Plugins de saisie, chacun seul (lancement de zsh déduit ; * = chargé par ~/.zshrc) :"
  P="$prefix/share" N="${DOTFILES_BENCH_RUNS:-10}" A="$h/aide.zsh" zsh -fc 'zmodload zsh/datetime
    t() { local s=$EPOCHREALTIME; repeat $N zsh -fc "source ${(q)A}; $1" 2>/dev/null; print $(( (EPOCHREALTIME - s) * 1000 / N )) }
    nu=$(t :)
    for d f m in zsh-autosuggestions zsh-autosuggestions.zsh "*" zsh-fast-syntax-highlighting fast-syntax-highlighting.plugin.zsh "*" zsh-syntax-highlighting zsh-syntax-highlighting.zsh " "; do
      [[ -r $P/$d/$f ]] || continue
      [[ $d == zsh-syntax-highlighting && ! -r $P/zsh-fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh ]] && m="*"
      v=$(( $(t "_dotfiles_plugin ${(q)P}/$d $f && source \$REPLY") - nu )); (( v < 0 )) && v=0
      printf "  %s %-28s %6.1f ms\n" $m $d $v
    done'
  rm -r "$h"
}

cmd_bench() {
  local detail=0 empty base full prompt extra star="" start rest
  case "${1:-}" in "") ;; --detail) detail=1 ;; *) die "Usage : dotfiles bench [--detail]" ;; esac
  command -v zsh >/dev/null 2>&1 || die "zsh introuvable"
  empty="$(mktemp -d)"
  # Socle : zsh + config système de macOS (/etc/zshrc), sans notre config ; même mesure jusqu'au prompt
  base="$(SHELL_SESSIONS_DISABLE=1 ZDOTDIR="$empty" bench_ms "$BENCH_PROMPT")"
  # Complet : avec ~/.zshenv et ~/.zshrc ; puis jusqu'au premier prompt, plugins compris
  full="$(unset ZDOTDIR; bench_ms)"
  prompt="$(unset ZDOTDIR; bench_ms "$BENCH_PROMPT")"
  rmdir "$empty" 2>/dev/null   # dossier vide : rmdir suffit
  # Coût de l'invite dans ce dossier (git, langages détectés…)
  command -v starship >/dev/null 2>&1 && star="$(BENCH_STAR_RUNS="${DOTFILES_BENCH_RUNS:-10}" zsh -fc 'zmodload zsh/datetime; s=$EPOCHREALTIME
    repeat $BENCH_STAR_RUNS starship prompt >/dev/null 2>&1; printf "%.0f" $(( (EPOCHREALTIME - s) * 1000 / BENCH_STAR_RUNS ))')"
  case "$base$full$prompt" in ''|*[!0-9]*) die "Mesure impossible" ;; esac
  extra=$((prompt - base)); start=$((full - base)); [ $start -gt 0 ] || start=0
  # Le reste du premier prompt : plugins de saisie (autosuggestions, coloration) et hooks precmd
  rest=$((extra - start - ${star:-0})); [ $rest -gt 0 ] || rest=0
  info "  Socle macOS (zsh + /etc/zshrc)      : ${base} ms — hors de notre contrôle"
  info "  Premier prompt, plugins de saisie   : ${prompt} ms — ce que tu ressens, dont notre config :"
  info "    démarrage (~/.zshrc)              : ${start} ms"
  [ -z "$star" ] || info "    invite starship (ce dossier)      : ${star} ms — détail : starship timings"
  info "    plugins de saisie et hooks        : ${rest} ms"
  if [ "$extra" -le 150 ]; then ok "Notre config ajoute ${extra} ms jusqu'au premier prompt (objectif ≤ 150 ms)"
  else warn "Notre config ajoute ${extra} ms jusqu'au premier prompt (objectif ≤ 150 ms) → dotfiles bench --detail, et « Lenteur du shell » dans docs/depannage.md"; fi
  [ $detail = 0 ] || { info ""; info "  Démarrage et plugins, les plus coûteux (zprof) :"; bench_detail; }
}
