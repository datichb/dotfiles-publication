# shellcheck shell=bash
# dotfiles : Claude Code et opencode, comptes IA par dossier, serveurs MCP.
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── Outils IA ────────────────────────────────────────────────────────────────
tool_key() {
  case "$1" in
    claude-code|claude_code|claude) printf 'claude_code' ;;
    opencode) printf 'opencode' ;;
    *) return 1 ;;
  esac
}
tool_bin()   { case "$1" in claude_code) printf claude ;; opencode) printf opencode ;; esac; }
tool_label() { case "$1" in claude_code) printf 'Claude Code' ;; opencode) printf opencode ;; esac; }
tool_brew()  { case "$1" in claude_code) printf -- '--cask claude-code' ;; opencode) printf opencode ;; esac; }

# Choisit (ou crée) le compte qui sert de passerelle à un outil ; résultat dans $PICKED
PICKED=""
pick_gateway() {
  local accts n=0 i k t
  accts="$(toml_accounts | awk -F'\t' '$2 == "litellm" || $2 == "bedrock" { print $1 "\t" $2 }')"
  if [ -z "$accts" ]; then
    ask i "Passerelle : (1) LiteLLM  (2) Bedrock" 1
    case "$i" in 1) t=litellm ;; 2) t=bedrock ;; *) die "Choix invalide" ;; esac
    cmd_account_add --type "$t" --no-apply || exit 1
    PICKED="$ADDED_NAME"; return 0
  fi
  printf '  Passerelle :'
  while IFS="$(printf '\t')" read -r k t; do n=$((n + 1)); printf '  (%s) %s [%s]' "$n" "$k" "$t"; done <<EOF
$accts
EOF
  printf '  (%s) nouveau LiteLLM  (%s) nouveau Bedrock\n' "$((n + 1))" "$((n + 2))"
  ask i "Choix" 1
  if [ "$i" = "$((n + 1))" ] || [ "$i" = "$((n + 2))" ]; then
    t=litellm; [ "$i" = "$((n + 2))" ] && t=bedrock
    cmd_account_add --type "$t" --no-apply || exit 1
    PICKED="$ADDED_NAME"
  else
    PICKED="$(printf '%s\n' "$accts" | sed -n "${i}p" | cut -f1)"
    [ -n "$PICKED" ] || die "Choix invalide"
  fi
}

# Affiche les modèles de la passerelle ; résultat (séparé par des virgules) dans $AVAILABLE
AVAILABLE=""
show_models() {
  local list
  list="$(fetch_models "$1")"
  if [ -n "$list" ]; then
    info "  Modèles proposés par la passerelle :"
    printf '%s\n' "$list" | sed 's/^/    · /'
    AVAILABLE="$(printf '%s\n' "$list" | paste -sd, -)"
  else
    warn "Liste des modèles indisponible (clé, réseau ou passerelle) : saisis-les à la main"
    AVAILABLE=""
  fi
}

cmd_tool_add() {
  local key no_apply=0 yes=0 t="" a
  for a in "$@"; do case "$a" in --no-apply) no_apply=1 ;; -y|--yes) yes=1 ;; -*) die "Option inconnue : $a" ;; *) t="$a" ;; esac; done
  key="$(tool_key "$t")" || die "Outil inconnu : $t (claude-code ou opencode)"
  ensure_config
  toml_tools | awk -F'\t' -v k="$key" '$1 == k { f = 1 } END { exit !f }' \
    && die "$(tool_label "$key") est déjà configuré (dotfiles set tool … pour le modifier)"
  section "$(tool_label "$key")"

  local bin; bin="$(tool_bin "$key")"
  if ! command -v "$bin" >/dev/null 2>&1; then
    if [ "$yes" = 1 ] || ask_yn "  $(tool_label "$key") n'est pas installé. L'installer avec Homebrew ?" o; then
      # shellcheck disable=SC2046
      brew install $(tool_brew "$key") || warn "Installation échouée : à refaire à la main"
    fi
  fi

  # Le compte IA se choisit à chaque lancement (DOTFILES_GATEWAY, passerelle de la casquette, compte par
  # défaut) : l'outil ne garde qu'un repli. On ne demande que s'il n'y a aucun compte, ou plusieurs sans
  # rien pour trancher.
  local account="" backend region="" model="" models="" n
  n="$(toml_accounts | awk -F'\t' '$2 == "litellm" || $2 == "bedrock"' | grep -c .)"
  [ "$n" = 0 ] || account="$(cd "$HOME" && gateway_resolve "$key" 2>/dev/null)" || account=""
  [ -n "$account" ] || [ "$n" != 1 ] || account="$(toml_accounts | awk -F'\t' '$2 == "litellm" || $2 == "bedrock" { print $1 }')"
  # Avec des casquettes, le compte vient du dossier : le repli ne sert qu'aux dossiers sans passerelle et
  # n'est jamais écrit dans les réglages globaux s'il appartient à une casquette. Rien à demander :
  # un compte commun d'abord, sinon le premier (régression : tool add redemandait la passerelle).
  if [ -z "$account" ] && [ "$n" -gt 1 ] && casquettes_active; then
    local c o first=""
    for c in $(toml_accounts | awk -F'\t' '$2 == "litellm" || $2 == "bedrock" { print $1 }'); do
      [ -n "$first" ] || first="$c"; o="$(casquette_owner "$c")"
      if [ -z "$o" ] || [ "$o" = commun ]; then account="$c"; break; fi
    done
    [ -n "$account" ] || account="$first"
  fi
  if [ -n "$account" ]; then
    info "  Compte IA : choisi à chaque lancement selon la casquette du dossier (dotfiles ia) ; repli : $account"
  else
    [ "$n" = 0 ] || info "  Plusieurs comptes IA et aucun par défaut : celui-ci servira de repli (sinon dotfiles ia default <compte>)"
    pick_gateway; account="$PICKED"
  fi
  backend="$(account_field "$account" 2)"

  if [ "$backend" = litellm ]; then
    # Modèles et modèle par défaut appartiennent au compte : déjà là, on les garde
    models="$(account_field "$account" 13)"; model="$(account_field "$account" 14)"
    if [ "$key" = opencode ] && [ -z "$models" ]; then
      show_models "$account"
      ask models "Modèles à déclarer dans opencode (séparés par des virgules)" "$AVAILABLE"
      models="$(normalize_models "$models")"
      valid_models "$models" || die "Liste de modèles invalide"
      [ -n "$model" ] || ask model "Modèle par défaut" "${models%%,*}"
    elif [ -z "$model" ]; then
      ask model "Modèle par défaut (vide = choisir avec /model)" ""
    fi
    valid_model "$model" || die "Modèle invalide : $model"
    [ -z "$models" ] || [ -n "$(account_field "$account" 13)" ] || toml_set_key account "$account" models "$models" || die "Modèles non enregistrés sur le compte"
    [ -z "$model" ] || [ -n "$(account_field "$account" 14)" ] || toml_set_key account "$account" model "$model" || die "Modèle non enregistré sur le compte"
    models=""; model=""
  else
    ask region "Région AWS" "$(account_field "$account" 7)"
    valid_region "$region" || die "Région invalide : $region"
    ask model "Modèle par défaut (vide = défaut de l'outil)" ""
  fi
  valid_model "$model" || die "Modèle invalide : $model"

  {
    printf '\n[data.tools.%s]\n' "$key"
    printf 'profile = "standard"\naccount = "%s"\n' "$account"
    [ -n "$region" ] && printf 'region = "%s"\n' "$region"
    [ -n "$model" ]  && printf 'model = "%s"\n' "$model"
    [ -n "$models" ] && printf 'models = "%s"\n' "$models"
  } >> "$CHEZMOI_CONFIG"
  ok "$(tool_label "$key") configuré (passerelle : $account)"
  [ "$no_apply" = 1 ] || dotfiles_apply
}

cmd_tool_list() {
  local rows detail=0; rows="$(toml_tools)"
  case "${1:-}" in --modeles|--models) detail=1 ;; "") ;; *) die "Usage : dotfiles tool list [--modeles]" ;; esac
  section "Outils IA" "$(printf '%s\n' "$rows" | grep -c .)"
  [ -n "$rows" ] || { empty "Aucun outil configuré. → dotfiles tool add claude-code"; return 0; }
  # Les modèles déclarés (souvent des dizaines) : leur nombre dans le tableau, la liste avec --modeles
  local out; out="$(printf '%s\n' "$rows" | tr '\t' '\037' | while IFS="$(printf '\037')" read -r k _ a m _ ms _ _ _; do
    if [ "$(account_field "$a" 2)" = litellm ]; then
      [ -n "$(account_field "$a" 14)" ] && m="$(account_field "$a" 14)"
      [ -n "$(account_field "$a" 13)" ] && ms="$(account_field "$a" 13)"
    fi
    printf '%s\t%s\t%s\t%s\n' "$k" "${a:--}" "${m:-(défaut)}" "$ms"
  done)"
  if [ $detail = 1 ]; then
    printf '%s\n' "$out" | while IFS="$(printf '\t')" read -r k a m ms; do
      info ""; info "  ${C_B}$k${C_Z}  ${C_D}($a, défaut : $m)${C_Z}"
      if [ -n "$ms" ]; then printf '%s\n' "$ms" | tr ',' '\n' | sed 's/^ *//; /^$/d; s/^/    · /'
      else info "    ${C_D}aucun modèle déclaré${C_Z}"; fi
    done
    return 0
  fi
  { printf 'OUTIL\tPASSERELLE\tMODÈLE PAR DÉFAUT\tMODÈLES\n'
    printf '%s\n' "$out" | while IFS="$(printf '\t')" read -r k a m ms; do
      printf '%s\t%s\t%s\t%s\n' "$k" "$a" "$m" "$( [ -n "$ms" ] && printf '%s' "$ms" | tr ',' '\n' | grep -c '[^ ]' || echo -)"
    done; } | table
  printf '%s\n' "$out" | cut -f4 | grep -q . && info "  ${C_D}La liste des modèles : dotfiles tool list --modeles${C_Z}"
  return 0
}

# ── Comptes IA : lequel sert où ───────────────────────────────────────────────
# Le compte est choisi à chaque lancement de claude et d'opencode (dotfiles-gateway) :
# DOTFILES_GATEWAY, puis la passerelle de la casquette du dossier, puis le défaut commun.
cmd_ia() {
  case "${1:-}" in
    ""|list|ls) cmd_ia_list "${2:-}" ;;
    --json) cmd_ia_list --json ;;
    use) shift; cmd_ia_use "$@" ;;
    default) [ $# -ge 2 ] || die "Usage : dotfiles ia default <compte> (\"\" = retirer)"; cmd_ia_default "$2" ;;
    *) die "Usage : dotfiles ia [list] | ia use <compte> | ia default <compte|\"\">" ;;
  esac
}

cmd_ia_list() {
  local rows cl oc here dflt
  rows="$(toml_accounts | awk -F'\t' '$2 == "litellm" || $2 == "bedrock" { print $1 "\t" $2 "\t" ($2 == "bedrock" ? $7 : $8) }')"
  if [ "${1:-}" = --json ]; then
    cl="$(gateway_resolve claude-code 2>/dev/null)"; oc="$(gateway_resolve opencode 2>/dev/null)"; dflt="$(data_get gateway_default)"
    printf '%s\n' "$rows" | while IFS="$(printf '\t')" read -r n t h; do
      [ -n "$n" ] || continue
      printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$t" "$h" "$(casquettes_active && casquette_owner "$n")" "$(gateway_allowed "$n" && echo 1)"
    done | jq -Rn --arg cl "$cl" --arg oc "$oc" --arg d "$dflt" --arg here "$(casquette_here 2>/dev/null)" \
      '{here: {casquette: (if $here == "" then null else $here end), claude: (if $cl == "" then null else $cl end), opencode: (if $oc == "" then null else $oc end)},
        accounts: [inputs | split("\t") | {name: .[0], type: .[1], address: .[2], casquette: (.[3] | if . == "" then null else . end),
                   allowed_here: (.[4] == "1"), default: (.[0] == $d)}]}'
    return 0
  fi
  section "Comptes IA" "$(printf '%s\n' "$rows" | grep -c .)"
  [ -n "$rows" ] || { empty "Aucun compte IA. → dotfiles account add --type litellm"; return 0; }
  cl="$(gateway_resolve claude-code 2>/dev/null)"; oc="$(gateway_resolve opencode 2>/dev/null)"
  here="$(casquette_here 2>/dev/null)"; dflt="$(data_get gateway_default)"
  info "  Ici${here:+ (casquette $here)} : claude → ${cl:-aucun}, opencode → ${oc:-aucun}"
  { printf '  NOM\tTYPE\tCASQUETTE\tADRESSE / RÉGION\tÉTAT\n'
  printf '%s\n' "$rows" | while IFS="$(printf '\t')" read -r n t h; do
    local mark=" " note="" owner=""
    casquettes_active && owner="$(casquette_owner "$n")"
    if [ "$n" = "$cl" ] || [ "$n" = "$oc" ]; then mark="●"; fi
    gateway_allowed "$n" || note="interdit ici"
    [ "$n" != "$dflt" ] || note="défaut${note:+, $note}"
    printf '%s %s\t%s\t%s\t%s\t%s\n' "$mark" "$n" "$t" "${owner:--}" "$h" "$note"
  done; } | table
}

# Un compte valable pour une passerelle : LiteLLM ou Bedrock
ia_check_account() {
  [ -n "$1" ] || die "Compte manquant (dotfiles ia pour la liste)"
  case "$(account_field "$1" 2)" in litellm|bedrock) ;; "") die "Compte inconnu : $1" ;; *) die "$1 n'est pas un compte LiteLLM ou Bedrock" ;; esac
}

# ia default : le compte des dossiers qui n'ont pas de passerelle (réglages globaux de Claude Code
# et d'opencode). Seulement un compte commun : un compte de casquette n'y est jamais écrit.
cmd_ia_default() {
  local acct="$1" owner
  if [ -n "$acct" ]; then
    ia_check_account "$acct"
    owner="$(casquettes_active && casquette_owner "$acct")"
    [ -z "$owner" ] || [ "$owner" = commun ] || die "$acct appartient à la casquette $owner : le défaut est un compte commun (dotfiles set account $acct casquette \"\")"
  fi
  data_set gateway_default "$(toml_quote "$acct")"
  ok "Compte IA par défaut : ${acct:-(retiré)}"
  dotfiles_apply
}

# ia use : le compte de la casquette du dossier courant (écrit sa passerelle dans casquettes.toml).
# Hors casquette, ou sans le module brain : le défaut commun.
cmd_ia_use() {
  local acct="${1:-}" here
  case "$acct" in -*) die "Option inconnue : $acct (la passerelle se choisit par casquette, pas par outil)" ;; esac
  [ $# -le 1 ] || die "Usage : dotfiles ia use <compte>"
  ia_check_account "$acct"
  gateway_allowed "$acct" || die "$acct n'est pas autorisé ici (casquette $(casquette_owner "$acct"), dossier $(casquette_here)) : place-toi dans un dossier de cette casquette"
  here="$(casquette_here 2>/dev/null)"
  if brain_enabled && [ -n "$here" ] && [ "$here" != commun ]; then
    brain_casq_run casquette passerelle "$here" "$acct" || exit 1
  else
    cmd_ia_default "$acct"
  fi
}

cmd_models() {
  local name="${1:-}" t
  if [ -z "$name" ]; then
    for t in opencode claude-code; do
      name="$(gateway_resolve "$t" 2>/dev/null)"
      [ "$(gateway_type "$name")" = litellm ] && break || name=""
    done
    [ -n "$name" ] || die "Aucun compte LiteLLM utilisable ici (dotfiles ia ; dotfiles models <compte>)"
  fi
  [ "$(account_field "$name" 2)" = litellm ] || die "$name n'est pas un compte LiteLLM"
  gateway_allowed "$name" || die "$name n'est pas autorisé ici (casquette $(casquette_owner "$name"), dossier $(casquette_here)) : place-toi dans un dossier de cette casquette (dotfiles casquette list)"
  fetch_models "$name" || die "Impossible de lister les modèles (clé expirée ? adresse ? réseau ?)"
}

# ── Serveurs MCP (Claude Code et opencode) ───────────────────────────────────
# Déclarés dans [[data.mcp]] : exportés avec la config, posés par le générateur
# dans ~/.claude.json et dans opencode.json. Les jetons vivent dans le trousseau
# (secrets « mcp-<serveur> », « mcp-<serveur>-2 »…) et ne sont fournis au serveur
# qu'à son démarrage, par dotfiles-secret-exec.
mcp_exists() { toml_mcp | awk -F'\t' -v n="$1" '$1 == n { f = 1 } END { exit !f }'; }
valid_mcp_name() { printf '%s' "$1" | grep -Eq '^[a-z0-9][a-z0-9-]{0,29}$'; }
valid_header() { printf '%s' "$1" | grep -Eq '^[A-Za-z0-9-]{1,64}$'; }
no_ctrl() { case "$1" in *[[:cntrl:]]*) return 1 ;; esac; return 0; }

# mcp_write_toml SPEC_JSON — ajoute le bloc [[data.mcp]] (chaînes JSON = chaînes TOML valides)
mcp_write_toml() {
  jq -r '
    def kv: to_entries | map("\(.key) = \(.value | tojson)") | join(", ");
    "", "[[data.mcp]]", "name = \(.name | tojson)",
    (if (.command // []) != [] then "command = [\(.command | map(tojson) | join(", "))]" else empty end),
    (if (.url // "") != "" then "url = \(.url | tojson)" else empty end),
    (if (.header // "") != "" then "header = \(.header | tojson)" else empty end),
    (if (.header_prefix // "") != "" then "header_prefix = \(.header_prefix | tojson)" else empty end),
    (if (.secret // "") != "" then "secret = \(.secret | tojson)" else empty end),
    (if (.vars // {}) != {} then "vars = { \(.vars | kv) }" else empty end),
    (if (.secrets // {}) != {} then "secrets = { \(.secrets | kv) }" else empty end),
    (if (.tools // []) != [] then "tools = [\(.tools | map(tojson) | join(", "))]" else empty end)
  ' <<<"$1" >> "$CHEZMOI_CONFIG"
}

# Nom du secret n°I d'un serveur : mcp-<serveur>, puis mcp-<serveur>-2…
mcp_secret_name() { if [ "$2" -le 1 ]; then printf 'mcp-%s' "$1"; else printf 'mcp-%s-%s' "$1" "$2"; fi; }

# mcp_store_token NOM JETON — enregistre sans saisie (reprise) ; code 1 si échec
mcp_store_token() {
  valid_token "$2" && kc_set "$1" "$2" && [ "$(kc_get "$1")" = "$2" ] || return 1
  expiry_set "$1" none
}

cmd_mcp_add() {
  local name="${1:-}" url="" header="" prefix="" tools="" vars='{}' secvars="" a k v
  [ -n "$name" ] || die "Usage : dotfiles mcp add <nom> [--var NOM=valeur]… [--secret NOM]… [--tools claude,opencode] -- <commande> [arguments…]
       dotfiles mcp add <nom> --url <adresse> [--header <Nom>[:<préfixe>]] [--tools …]"
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --url)    need_arg "$1" "$@"; url="$2"; shift 2 ;;
      --header) need_arg "$1" "$@"; header="$2"; shift 2 ;;
      --tools)  need_arg "$1" "$@"; tools="$2"; shift 2 ;;
      --var)    need_arg "$1" "$@"
                case "$2" in *=*) ;; *) die "--var attend NOM=valeur" ;; esac
                k="${2%%=*}"; v="${2#*=}"
                valid_envvar "$k" || die "Variable invalide : $k"
                no_ctrl "$v" || die "Valeur invalide pour $k"
                printf '%s' "$v" | grep -Eq "$SECRET_PATTERN" && die "$k ressemble à un jeton : utilise --secret $k (il ira dans le trousseau)"
                vars="$(jq --arg k "$k" --arg v "$v" '. + {($k): $v}' <<<"$vars")"; shift 2 ;;
      --secret) need_arg "$1" "$@"; valid_envvar "$2" || die "Variable invalide : $2"
                case " $secvars " in *" $2 "*) die "$2 en double" ;; esac
                secvars="$secvars${secvars:+ }$2"; shift 2 ;;
      --) shift; break ;;
      *) die "Option inconnue : $1 (la commande du serveur se place après --)" ;;
    esac
  done
  ensure_config
  valid_mcp_name "$name" || die "Nom invalide : minuscules, chiffres et tirets, 30 caractères au plus"
  mcp_exists "$name" && die "Le serveur MCP « $name » existe déjà (dotfiles mcp remove $name)"
  [ -n "$url" ] || [ $# -gt 0 ] || die "Indique une commande (après --) ou une adresse (--url)"
  [ -n "$url" ] && [ $# -gt 0 ] && die "Une commande ou une adresse, pas les deux"
  for a in "$@"; do
    no_ctrl "$a" || die "Argument invalide"
    printf '%s' "$a" | grep -Eq "$SECRET_PATTERN" && die "Un argument ressemble à un jeton : passe-le par --secret si le serveur sait le lire dans une variable"
  done
  local tj='[]'
  if [ -n "$tools" ]; then
    tj="$(printf '%s' "$tools" | tr ',' '\n' | jq -R . | jq -s 'map(select(length > 0)) | unique')"
    jq -e 'length > 0 and all(. == "claude" or . == "opencode")' <<<"$tj" >/dev/null || die "--tools : claude, opencode ou claude,opencode"
    [ "$(jq length <<<"$tj")" = 2 ] && tj='[]'
  fi
  local spec
  spec="$(jq -n --arg n "$name" --argjson t "$tj" '{name: $n, tools: $t}')"
  if [ -n "$url" ]; then
    valid_url "$url" || die "Adresse refusée ($url) : $(url_problem "$url")"
    [ -z "$secvars" ] && [ "$vars" = '{}' ] || die "--var et --secret s'appliquent à un serveur lancé par une commande (pour une adresse : --header)"
    spec="$(jq --arg u "$url" '. + {url: $u}' <<<"$spec")"
    if [ -n "$header" ]; then
      case "$header" in *:*) prefix="$(printf '%s' "${header#*:}" | sed 's/^[ \t]*//; s/[ \t]*$//')" ;; esac
      header="${header%%:*}"
      valid_header "$header" || die "En-tête invalide : $header"
      no_ctrl "$prefix" || die "Préfixe invalide"
      [ -z "$prefix" ] || prefix="$prefix "
      info "  Jeton de l'en-tête $header (lu dans le trousseau et passé par mcp-remote, jamais écrit sur disque)"
      "$HOME/.local/bin/secret" set "mcp-$name" || die "Serveur non ajouté (jeton non enregistré)"
      spec="$(jq --arg h "$header" --arg p "$prefix" --arg s "mcp-$name" '. + {header: $h, header_prefix: $p, secret: $s}' <<<"$spec")"
    fi
  else
    [ -z "$header" ] || die "--header ne s'applique qu'à une adresse (--url)"
    # Un argument par ligne (aucun retour à la ligne possible : vérifié plus haut)
    local cj; cj="$(printf '%s\n' "$@" | jq -R . | jq -sc .)" || die "Arguments illisibles"
    spec="$(jq --argjson v "$vars" --argjson c "$cj" '. + {command: $c, vars: $v}' <<<"$spec")" || die "Déclaration impossible"
    local i=0 sn sec='{}'
    for k in $secvars; do
      i=$((i + 1)); sn="$(mcp_secret_name "$name" $i)"
      info "  Jeton de $k (lu dans le trousseau au démarrage du serveur, jamais écrit sur disque)"
      "$HOME/.local/bin/secret" set "$sn" || die "Serveur non ajouté (jeton non enregistré)"
      sec="$(jq --arg k "$k" --arg v "$sn" '. + {($k): $v}' <<<"$sec")"
    done
    spec="$(jq --argjson s "$sec" '. + {secrets: $s}' <<<"$spec")"
  fi
  mcp_write_toml "$spec"
  ok "Serveur MCP $name ajouté (Claude Code : /mcp ; opencode : opencode mcp list)"
  dotfiles_apply
}

cmd_mcp_list() {
  local rows; rows="$(toml_mcp)"
  section "Serveurs MCP" "$(printf '%s\n' "$rows" | grep -c .)"
  [ -n "$rows" ] || { empty "Aucun serveur MCP. → dotfiles mcp add <nom> -- <commande>, ou dotfiles mcp adopt"; return 0; }
  { printf 'NOM\tOUTILS\tCOMMANDE / ADRESSE\tJETONS\n'
  printf '%s\n' "$rows" | while IFS= read -r line; do
    local n c u s t what toks="-" x
    n="$(printf '%s' "$line" | cut -f1)"; c="$(printf '%s' "$line" | cut -f2)"; u="$(printf '%s' "$line" | cut -f3)"
    s="$(printf '%s' "$line" | cut -f4)"; t="$(printf '%s' "$line" | cut -f6)"
    what="${c:-$u}"; [ ${#what} -gt 46 ] && what="$(printf '%s' "$what" | cut -c1-43)..."
    if [ -n "$s" ]; then
      toks=""
      for x in $(printf '%s' "$s" | tr ',' ' '); do
        if kc_get "$x" >/dev/null 2>&1; then toks="$toks${toks:+, }$x ✓"; else toks="$toks${toks:+, }$x absent → secret set $x"; fi
      done
    fi
    printf '%s\t%s\t%s\t%s\n' "$n" "${t:-claude,opencode}" "$what" "$toks"
  done; } | table
}

cmd_mcp_remove() {
  local name="${1:-}" s x
  if [ -z "$name" ]; then
    # shellcheck disable=SC2046
    interactive && [ -n "$(toml_mcp)" ] && choose name "Serveur MCP à retirer" $(toml_mcp | cut -f1) || die "Usage : dotfiles mcp remove <nom>"
  fi
  ensure_config
  mcp_exists "$name" || die "Serveur MCP inconnu : $name"
  s="$(toml_mcp | awk -F'\t' -v n="$name" '$1 == n { print $4; exit }')"
  toml_remove_block mcp "$name"
  for x in $(printf '%s' "$s" | tr ',' ' '); do kc_del_all "$x" >/dev/null 2>&1; expiry_del "$x"; done
  ok "Serveur MCP $name retiré (et ses jetons)"
  dotfiles_apply
}

# ── mcp adopt : reprendre les serveurs déjà configurés à la main ─────────────
# Lit les serveurs de ~/.claude.json (portée utilisateur) et d'opencode.json,
# repère les jetons (variables *KEY*, *TOKEN*, *SECRET*…, en-têtes, motifs connus),
# les range dans le trousseau, et déclare le serveur dans la config.
# Sortie : un plan JSON par ligne (name, from, mode = local | remote | remote-header | skip…)
mcp_adopt_plans() {
  local cj="$HOME/.claude.json" oc="$HOME/.config/opencode/opencode.json" c='{}' o='{}'
  [ -s "$cj" ] && c="$(jq -c '.mcpServers // {}' "$cj" 2>/dev/null || echo '{}')"
  [ -s "$oc" ] && o="$(jq -c '.mcp.servers // {}' "$oc" 2>/dev/null || echo '{}')"
  jq -cn --argjson c "$c" --argjson o "$o" --arg pat "$SECRET_PATTERN" --arg known "$(toml_mcp | cut -f1 | paste -sd, -)" '
    def secretish($k; $v): ($v | type) == "string" and ($v | length) >= 8 and ($v | test("^\\$\\{") | not)
      and (($k | test("KEY|TOKEN|SECRET|PASSW|AUTH|CREDENTIAL|(^|_)PAT($|_)"; "i")) or ($v | test($pat)));
    def splitauth: if test("^[A-Za-z]+ [^ ]+$") then {prefix: (split(" ")[0] + " "), token: split(" ")[1]} else {prefix: "", token: .} end;
    def norm:
      if ((.type // "") | test("^(http|sse|remote)$")) or ((.url // "") != "" and .command == null) then
        {kind: "remote", url: .url, headers: (.headers // {})}
      elif (.command | type) == "array" then {kind: "local", cmd: .command, env: (.environment // {})}
      else {kind: "local", cmd: ([.command] + (.args // [])), env: (.env // {})} end;
    def header_plan($n; $from; $u; $h):
      ($h | sub("^[A-Za-z0-9-]+: *"; "")) as $val
      | if ($val | test("\\$\\{")) then {name: $n, from: $from, mode: "skip", reason: "en-tête tiré d’une variable : à déclarer à la main"}
        else ($val | splitauth) as $a
        | {name: $n, from: $from, mode: "remote-header", url: $u, header: ($h | split(":")[0]), prefix: $a.prefix, token: $a.token} end;
    def plan($n; $from):
      norm as $s
      | ($s.cmd // [] | map(test("^mcp-remote(@[^ ]+)?$")) | index(true)) as $mr
      | if $s.kind == "local" and $mr != null then
          $mr as $i | $s.cmd[$i + 1] as $u
          | [range(0; $s.cmd | length) as $j | select($s.cmd[$j] == "--header") | $s.cmd[$j + 1]] as $h
          | if ($h | length) == 0 then {name: $n, from: $from, mode: "remote", url: $u}
            elif ($h | length) == 1 and ($h[0] | test("^[A-Za-z0-9-]+:")) then header_plan($n; $from; $u; $h[0])
            else {name: $n, from: $from, mode: "skip", reason: "plusieurs en-têtes : à déclarer à la main"} end
        elif $s.kind == "remote" then
          ($s.headers | to_entries) as $h
          | if ($h | length) == 0 then {name: $n, from: $from, mode: "remote", url: $s.url}
            elif ($h | length) == 1 then header_plan($n; $from; $s.url; ($h[0].key + ": " + $h[0].value))
            else {name: $n, from: $from, mode: "skip", reason: "plusieurs en-têtes : à déclarer à la main"} end
        elif ([$s.cmd[] | select(test($pat))] | length) > 0 then
          {name: $n, from: $from, mode: "skip", reason: "jeton dans les arguments : à déclarer à la main avec --secret"}
        else ($s.env | to_entries) as $e
          | {name: $n, from: $from, mode: "local", cmd: $s.cmd,
             vars: ([$e[] | select(secretish(.key; .value) | not)] | from_entries),
             secrets: ([$e[] | select(secretish(.key; .value))] | from_entries)}
        end;
    ($known | split(",")) as $k
    | (($c | keys) + ($o | keys) | unique)[] as $n
    | select($k | index($n) | not)
    | ([if $c[$n] then "claude" else empty end, if $o[$n] then "opencode" else empty end]) as $from
    | if ($n | test("^[a-z0-9][a-z0-9-]{0,29}$") | not) then {name: $n, from: $from, mode: "skip", reason: "nom à renommer (minuscules, chiffres, tirets)"}
      else ($c[$n] // $o[$n]) | plan($n; $from) end'
}

cmd_mcp_adopt() {
  local yes=0
  case "${1:-}" in -y|--yes) yes=1 ;; "") ;; *) die "Usage : dotfiles mcp adopt [--yes]" ;; esac
  ensure_config
  local plans line n mode from toks="" adopted=0 k i sn spec tok sec
  plans="$(mcp_adopt_plans)" || die "Lecture des configs MCP impossible"
  [ -n "$plans" ] || { ok "Aucun serveur MCP à reprendre (tous déjà gérés, ou aucun)"; return 0; }
  while IFS= read -r line <&3; do
    [ -n "$line" ] || continue
    n="$(jq -r .name <<<"$line")"; mode="$(jq -r .mode <<<"$line")"
    from="$(jq -r '.from | map(if . == "claude" then "Claude Code" else . end) | join(", ")' <<<"$line")"
    info ""
    info "  ${C_B}$n${C_Z}  ${C_D}($from)${C_Z}"
    case "$mode" in
      skip) warn "ignoré : $(jq -r .reason <<<"$line")"; continue ;;
      local)
        info "    commande : $(jq -r '.cmd | join(" ")' <<<"$line")"
        [ "$(jq '.vars | length' <<<"$line")" = 0 ] || info "    variables gardées : $(jq -r '.vars | keys | join(", ")' <<<"$line")"
        [ "$(jq '.secrets | length' <<<"$line")" = 0 ] || info "    ${C_C}jetons → trousseau${C_Z} : $(jq -r '.secrets | keys | join(", ")' <<<"$line")" ;;
      remote) info "    adresse : $(jq -r .url <<<"$line")  ${C_D}(connexion OAuth dans l'outil)${C_Z}" ;;
      remote-header)
        info "    adresse : $(jq -r .url <<<"$line")"
        info "    ${C_C}en-tête $(jq -r .header <<<"$line") → trousseau${C_Z}, passé par mcp-remote" ;;
    esac
    [ "$yes" = 1 ] || ask_yn "  Le reprendre dans dotfiles ?" o || continue
    spec="$(jq -c '{name: .name}' <<<"$line")"
    case "$mode" in
      local)
        sec='{}'; i=0
        for k in $(jq -r '.secrets | keys[]' <<<"$line"); do
          i=$((i + 1)); sn="$(mcp_secret_name "$n" $i)"
          tok="$(jq -r --arg k "$k" '.secrets[$k]' <<<"$line")"
          mcp_store_token "$sn" "$tok" || { warn "$n : jeton $k non enregistré (trousseau verrouillé ? → secret unlock) : serveur laissé tel quel"; continue 2; }
          toks="$toks$tok
"
          sec="$(jq --arg k "$k" --arg v "$sn" '. + {($k): $v}' <<<"$sec")"
        done
        spec="$(jq -c --argjson p "$line" --argjson s "$sec" '. + {command: $p.cmd, vars: $p.vars, secrets: $s}' <<<"$spec")" ;;
      remote) spec="$(jq -c --argjson p "$line" '. + {url: $p.url}' <<<"$spec")" ;;
      remote-header)
        tok="$(jq -r .token <<<"$line")"; sn="mcp-$n"
        mcp_store_token "$sn" "$tok" || { warn "$n : jeton non enregistré (trousseau verrouillé ? → secret unlock) : serveur laissé tel quel"; continue; }
        toks="$toks$tok
"
        spec="$(jq -c --argjson p "$line" --arg s "$sn" '. + {url: $p.url, header: $p.header, header_prefix: $p.prefix, secret: $s}' <<<"$spec")" ;;
    esac
    mcp_write_toml "$spec"
    adopted=$((adopted + 1)); ok "$n repris"
  done 3<<PLANS
$plans
PLANS
  [ $adopted -gt 0 ] || return 0
  dotfiles_apply >/dev/null || warn "Génération incomplète : relance « dotfiles regen »"
  info ""
  ok "$(pl "$adopted" "serveur repris" "serveurs repris") : déclarés pour Claude Code et opencode, jetons dans le trousseau"
  [ -n "$toks" ] || return 0

  # Les jetons ont été en clair : copies restantes, et conseil de les renouveler
  local f live="" copies=""
  for f in "$HOME/.claude.json" "$HOME/.config/opencode/opencode.json" "$HOME"/.claude.json.* "$HOME"/.claude/backups/* "$HOME"/.claude/backups/.[!.]* "$HOME"/.config/opencode/opencode.json.*; do
    [ -f "$f" ] || continue
    printf '%s' "$toks" | grep -v '^$' | grep -qFf - "$f" 2>/dev/null || continue
    case "$f" in "$HOME/.claude.json"|"$HOME/.config/opencode/opencode.json") live="$live $f" ;; *) copies="$copies $f" ;; esac
  done
  [ -z "$live" ] || warn "Un jeton repris est encore écrit dans :$live (serveur d'un projet ? → claude mcp list dans ce projet)"
  if [ -n "$copies" ]; then
    warn "Des sauvegardes contiennent encore ces jetons en clair :"
    for f in $copies; do info "      · ${f#"$HOME"/}"; done
    # shellcheck disable=SC2086
    if ask_yn "  Les supprimer ?" o; then rm -f $copies && ok "Sauvegardes supprimées"; fi
  fi
  info "  ${C_D}Ces jetons ont été écrits en clair (et copiés d'un Mac à l'autre) : renouvelle-les, puis secret set <nom> --expires AAAA-MM-JJ.${C_Z}"
}
