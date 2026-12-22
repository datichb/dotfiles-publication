# shellcheck shell=bash
# dotfiles : comptes git et IA, signature des commits, jetons (renouveler, incident).
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── account add ──────────────────────────────────────────────────────────────
ADDED_NAME=""
cmd_account_add() {
  local type="" no_apply=0 casq="" casq_set=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --type) need_arg "$1" "$@"; type="$2"; shift 2 ;;
      --casquette) need_arg "$1" "$@"; casq="$2"; casq_set=1; shift 2 ;;
      --no-apply) no_apply=1; shift ;;
      *) die "Option inconnue : $1" ;;
    esac
  done
  ensure_config
  if [ "$casq_set" = 1 ]; then
    brain_enabled || die "--casquette demande le module brain (dotfiles module add brain)"
    casquettes_active || die "Aucune casquette encore → dotfiles casquette add <nom>"
    casquette_known "${casq:-commun}" || die "Casquette inconnue : $casq (dotfiles casquette list)"
  fi
  section "Nouveau compte"
  [ -n "$type" ] || choose type "Type de compte" --default github github gitlab ghcr service litellm bedrock || die "Type de compte attendu : github, gitlab, ghcr, service, litellm ou bedrock"
  local host="" login="" name="" fullname="" email="" region="" url="" link="" env="" tools="" def

  case "$type" in
    github|gitlab)
      if [ "$type" = github ]; then ask host "Hôte" github.com
      else ask host "Hôte (ex. gitlab.entreprise.example)" ""; fi
      valid_host "$host" || die "Hôte invalide : $host"
      ask login "Login (ton identifiant $type, pas ton email)"
      valid_token "$login" || die "Login invalide (pas d'espace ni de guillemet)"
      def="$(slug "$type-$login")"
      ask name "Nom du compte (= nom du dossier)" "$def"
      def="$(toml_accounts | awk -F'\t' '$6 != "" { print $6; exit }')"
      ask fullname "Nom affiché dans les commits" "$def"
      valid_text "$fullname" || die "Nom invalide (pas de guillemet ni d'antislash)"
      ask email "Email des commits"
      valid_email "$email" || die "Email refusé (« $email ») : $(email_problem "$email")"
      ;;
    ghcr)
      info "  Registre de conteneurs GitHub (docker pull ghcr.io/…), jeton choisi selon le dossier."
      ask host "Registre" ghcr.io
      valid_host "$host" || die "Registre invalide : $host"
      def="$(toml_accounts | awk -F'\t' '$2 == "github" { print $1; exit }')"
      info "  Comptes git : $(toml_accounts | awk -F'\t' '$2 == "github" || $2 == "gitlab" { printf "%s ", $1 }')"
      ask link "Dossier du compte git où l'utiliser (« partout » pour tous les dossiers)" "${def:-partout}"
      [ "$link" = partout ] && link=""
      if [ -n "$link" ]; then
        case "$(account_field "$link" 2)" in github|gitlab) ;; *) die "« $link » n'est pas un compte git" ;; esac
      fi
      ask login "Login GitHub" "$( [ -n "$link" ] && account_field "$link" 4)"
      valid_token "$login" || die "Login invalide (pas d'espace ni de guillemet)"
      if [ -n "$link" ]; then def="$link-ghcr"; else def="$(slug "ghcr-$login")"; fi
      ask name "Nom du compte" "$def"
      ;;
    service)
      info "  Jeton fourni à certaines commandes par une variable d'environnement (ex. NPM_TOKEN pour npm),"
      info "  seulement pendant la commande et selon le dossier."
      ask name "Nom du compte (ex. npm-registre)" ""
      ask env "Variable attendue par l'outil" ""
      valid_envvar "$env" || die "Variable invalide : majuscules, chiffres et _ (ex. NPM_TOKEN)"
      ask tools "Commandes qui la reçoivent (séparées par des virgules)" ""
      tools="$(printf '%s' "$tools" | tr -d ' ')"
      valid_cmds "$tools" || die "Commandes invalides, ou réservées (git, gh, glab, claude, opencode…)"
      def="$(toml_accounts | awk -F'\t' '$2 == "github" || $2 == "gitlab" { print $1; exit }')"
      ask link "Dossier du compte git où la fournir (« partout » pour tous les dossiers)" "${def:-partout}"
      [ "$link" = partout ] && link=""
      if [ -n "$link" ]; then
        case "$(account_field "$link" 2)" in github|gitlab) ;; *) die "« $link » n'est pas un compte git" ;; esac
      fi
      ;;
    bedrock)
      ask name "Nom de la clé" "bedrock"
      ask region "Région AWS" "eu-west-3"
      valid_region "$region" || die "Région invalide : $region"
      ;;
    litellm)
      ask url "Adresse de la passerelle (ex. https://litellm.entreprise.example, ou http://127.0.0.1:1234 pour LM Studio, :11434 pour Ollama)" ""
      url="$(normalize_url "$url")"
      valid_url "$url" || die "Adresse refusée ($url) : $(url_problem "$url")"
      ask name "Nom du compte" "litellm"
      ;;
    *) die "Type inconnu : $type (github, gitlab, ghcr, service, litellm ou bedrock)" ;;
  esac

  case "$name" in *://*|*/*) die "Nom invalide : c'est une adresse. Le nom du compte est un simple mot (ex. $type-$(printf '%s' "${login:-perso}" | tr 'A-Z_.' 'a-z--'))" ;; esac
  valid_name "$name" || die "Nom invalide : minuscules, chiffres et tirets uniquement"
  case "$name" in *"$AGENT_SUFFIX") die "Nom réservé : « …$AGENT_SUFFIX » désigne le jeton des agents d'un compte (dotfiles account agent)" ;; esac
  account_exists "$name" && die "Le compte « $name » existe déjà"
  if toml_tools | awk -F'\t' -v n="$name" '$1 == n { f = 1 } END { exit !f }'; then die "Nom déjà pris"; fi

  # Module brain : la casquette du compte décide du trousseau de son jeton
  if [ "$casq_set" = 0 ] && brain_enabled && casquettes_active; then
    ask casq "Casquette ($(casquette_names | paste -sd, - | sed 's/,/, /g') ; vide = commun)" ""
    casquette_known "${casq:-commun}" || die "Casquette inconnue : $casq (dotfiles casquette list)"
  fi
  [ "$casq" = commun ] && casq=""
  token_hint "$type" "$host"
  if [ "$type" = litellm ] && is_local_url "$url"; then
    # Serveur de modèles local (ADR 0018) : clé facultative ; vide, rien au trousseau
    local lk=""
    printf '  Clé du serveur local (saisie masquée ; vide si aucune, le cas de LM Studio et d'"'"'Ollama) : '; IFS= read -rs lk || lk=""; echo
    if [ -n "$lk" ]; then
      if casquettes_active; then printf '%s\n%s\n\n' "$lk" "$lk" | "$HOME/.local/bin/secret" set "${casq:-commun}/$name" >/dev/null || die "Compte non ajouté (clé non enregistrée)"
      else printf '%s\n%s\n\n' "$lk" "$lk" | "$HOME/.local/bin/secret" set "$name" >/dev/null || die "Compte non ajouté (clé non enregistrée)"; fi
    fi
    info "  ${C_D}Serveur local : déclare la taille de contexte chargée, pour qu'opencode compacte à temps : dotfiles set account $name context 32768${C_Z}"
  elif casquettes_active; then "$HOME/.local/bin/secret" set "${casq:-commun}/$name" || die "Compte non ajouté (jeton non enregistré)"
  else "$HOME/.local/bin/secret" set "$name" || die "Compte non ajouté (jeton non enregistré)"; fi

  {
    printf '\n[[data.accounts]]\n'
    printf 'name = "%s"\ntype = "%s"\n' "$name" "$type"
    [ -n "$host" ]     && printf 'host = "%s"\n' "$host"
    [ -n "$login" ]    && printf 'login = "%s"\n' "$login"
    [ -n "$fullname" ] && printf 'fullname = "%s"\n' "$fullname"
    [ -n "$email" ]    && printf 'email = "%s"\n' "$email"
    [ -n "$region" ]   && printf 'region = "%s"\n' "$region"
    [ -n "$url" ]      && printf 'url = "%s"\n' "$url"
    [ -n "$link" ]     && printf 'link = "%s"\n' "$link"
    [ -n "$env" ]      && printf 'env = "%s"\n' "$env"
    [ -n "$tools" ]    && printf 'tools = "%s"\n' "$tools"
  } >> "$CHEZMOI_CONFIG"
  # shellcheck disable=SC2034  # lu par tool add (outils-ia.sh)
  ADDED_NAME="$name"
  ok "Compte $name configuré"
  [ -n "$casq" ] && brain_casq_run casquette assign "$name" "$casq"
  case "$type" in
    github|gitlab) info "  Dossier : $(workspace_root)/$name" ;;
    ghcr|service)
      local where="partout"; [ -n "$link" ] && where="dans $(workspace_root)/$link"
      if [ "$type" = ghcr ]; then info "  docker pull $host/… utilise ce jeton $where"
      else info "  $env est fourni à $(printf '%s' "$tools" | sed 's/,/, /g') $where. Rouvre le terminal pour l'activer."; fi ;;
  esac
  [ "$no_apply" = 1 ] || dotfiles_apply
}

# ── account list ─────────────────────────────────────────────────────────────
cmd_account_list() {
  local rows; rows="$(toml_accounts)"
  if [ "${1:-}" = --json ]; then   # jamais de jeton : nom, type, adresse, identifiant, expiration, casquette
    printf '%s\n' "$rows" | while IFS= read -r line; do
      [ -n "$line" ] || continue
      local n e; n="$(printf '%s' "$line" | cut -f1)"
      printf '%s\t%s\t%s\n' "$line" "$(expiry_get "$n")$(printf '\t')$(casquettes_active 2>/dev/null && casquette_owner "$n")" \
        "$(account_has_agent "$n" && { e="$(expiry_get "$n$AGENT_SUFFIX")"; printf '%s' "${e:-absent}"; })"
    done | jq -Rn '[inputs | split("\t") | {name: .[0], type: .[1],
        address: (if .[1] == "bedrock" then .[6] elif .[1] == "litellm" then .[7] elif .[1] == "github" and .[2] == "" then "github.com" else .[2] end),
        login: (.[3] // ""), email: (.[4] // ""), expires: (.[14] // "" | if . == "" then null else . end), casquette: (.[15] // "" | if . == "" then null else . end),
        agent_token: (.[0] as $n | .[16] // "" | if . == "" then null else {name: ($n + "--agent"), expires: (if . == "absent" or . == "none" then null else . end)} end)}]'
    return 0
  fi
  section "Comptes" "$(printf '%s\n' "$rows" | grep -c .)"
  [ -n "$rows" ] || { empty "Aucun compte. → dotfiles account add"; return 0; }
  { printf 'NOM\tTYPE\tHÔTE / ADRESSE / RÉGION\tLOGIN\tEXPIRATION\n'
  printf '%s\n' "$rows" | while IFS= read -r line; do
    local n t h l r exp
    n="$(printf '%s' "$line" | cut -f1)"; t="$(printf '%s' "$line" | cut -f2)"
    h="$(printf '%s' "$line" | cut -f3)"; l="$(printf '%s' "$line" | cut -f4)"
    r="$(printf '%s' "$line" | cut -f7)"
    [ "$t" = github ] && [ -z "$h" ] && h=github.com
    [ "$t" = bedrock ] && h="$r"
    [ "$t" = litellm ] && h="$(printf '%s' "$line" | cut -f8)"
    [ "$t" = ghcr ] && h="$h ($(printf '%s' "$line" | cut -f9 | sed 's/^$/partout/'))"
    [ "$t" = service ] && h="$(printf '%s' "$line" | cut -f10) → $(printf '%s' "$line" | cut -f11) ($(printf '%s' "$line" | cut -f9 | sed 's/^$/partout/'))"
    exp="$(expiry_get "$n")"
    printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$t" "$h" "${l:--}" "${exp:-jeton absent}"
    # Le jeton de ses agents (ADR 0016) : une ligne sous le compte, avec son expiration
    case "$t" in github|gitlab) if account_has_agent "$n"; then
      exp="$(expiry_get "$n$AGENT_SUFFIX")"
      printf '  ↳ agents\t%s\t%s\t%s\t%s\n' "-" "$n$AGENT_SUFFIX" "${l:--}" "${exp:-jeton absent}"
    fi ;; esac
  done; } | table
}

# ── account remove ───────────────────────────────────────────────────────────
repo_report() { # affiche les dépôts avec du travail non sauvegardé ; renvoie le nombre de dépôts
  local dir="$1" count=0 gitdir repo dirty unpushed stash
  while IFS= read -r gitdir; do
    repo="$(dirname "$gitdir")"; count=$((count + 1))
    dirty="$(git -C "$repo" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
    unpushed="$(git -C "$repo" for-each-ref --format='%(upstream)|%(upstream:track)' refs/heads 2>/dev/null \
      | awk -F'|' '$1 == "" || $2 ~ /ahead/ { n++ } END { print n + 0 }')"
    stash="$(git -C "$repo" stash list 2>/dev/null | wc -l | tr -d ' ')"
    if [ "$dirty" != 0 ] || [ "$unpushed" != 0 ] || [ "$stash" != 0 ]; then
      printf '      - %s :' "${repo#"$dir"/}" >&2
      [ "$dirty" != 0 ]    && printf ' %s' "$(pl "$dirty" "fichier modifié" "fichiers modifiés")" >&2
      [ "$unpushed" != 0 ] && printf ' %s' "$(pl "$unpushed" "branche non poussée" "branches non poussées")" >&2
      [ "$stash" != 0 ]    && printf ' %s stash' "$stash" >&2
      printf '\n' >&2
    fi
  done < <(find "$dir" -maxdepth 4 -name .git -prune 2>/dev/null)
  printf '%s' "$count"
}

# parse_repo_url ADRESSE → « hôte<TAB>chemin » (chemin sans .git : propriétaire/…/dépôt)
# https://hôte/a/b(.git), git@hôte:a/b(.git), ssh://git@hôte[:port]/a/b ; « a/b » seul : github.com
parse_repo_url() {
  local u="$1" host path
  case "$u" in
    https://*|http://*) u="${u#*://}"; u="${u#*@}"; host="${u%%/*}"; path="${u#*/}" ;;
    ssh://*)  u="${u#ssh://}"; u="${u#*@}"; host="${u%%/*}"; host="${host%%:*}"; path="${u#*/}" ;;
    *@*:*)    u="${u#*@}"; host="${u%%:*}"; path="${u#*:}" ;;
    */*)      case "$u" in */*/*|*:*) return 1 ;; esac; host=github.com; path="$u" ;;
    *) return 1 ;;
  esac
  path="${path%/}"; path="${path%.git}"
  case "$path" in */*) ;; *) return 1 ;; esac
  case "$path" in *..*|/*|*[!A-Za-z0-9._/-]*) return 1 ;; esac
  valid_host "$host" || return 1
  printf '%s\t%s\n' "$host" "$path"
}

# clone_account HÔTE PROPRIÉTAIRE [COMPTE] → nom du compte git (github/gitlab) pour ce dépôt
clone_account() {
  local host="$1" owner="$2" want="${3:-}" cands n i choice
  if [ -n "$want" ]; then
    [ "$(awk -F'\t' -v n="$want" '$1 == n { print $2 }' "$DOTFILES_ACCOUNTS_TSV")" != "" ] || die "Compte inconnu : $want"
    awk -F'\t' -v n="$want" -v h="$host" '$1 == n && ($2 == "github" || $2 == "gitlab") && $3 == h { f = 1 } END { exit !f }' "$DOTFILES_ACCOUNTS_TSV" \
      || die "Le compte $want n'est pas un compte git de $host"
    printf '%s' "$want"; return 0
  fi
  cands="$(awk -F'\t' -v h="$host" '($2 == "github" || $2 == "gitlab") && $3 == h { print $1 "\t" $4 }' "$DOTFILES_ACCOUNTS_TSV" 2>/dev/null)"
  n="$(printf '%s' "$cands" | grep -c .)"
  [ "$n" != 0 ] || die "Aucun compte pour $host → dotfiles account add"
  [ "$n" != 1 ] || { printf '%s' "${cands%%	*}"; return 0; }
  # Plusieurs comptes sur cet hôte : celui dont l'identifiant est le propriétaire du dépôt
  i="$(printf '%s\n' "$cands" | awk -F'\t' -v o="$owner" 'tolower($2) == tolower(o) { print $1; exit }')"
  [ -z "$i" ] || { printf '%s' "$i"; return 0; }
  printf '  Plusieurs comptes pour %s, aucun dont l'"'"'identifiant est « %s » :\n' "$host" "$owner" >&2
  printf '%s\n' "$cands" | awk -F'\t' '{ printf "    %d. %s%s\n", NR, $1, ($2 != "" ? "  (" $2 ")" : "") }' >&2
  printf '  Lequel ? [1-%s] ' "$n" >&2; IFS= read -r choice || choice=""
  case "$choice" in ''|*[!0-9]*) die "Choix invalide" ;; esac
  [ "$choice" -ge 1 ] && [ "$choice" -le "$n" ] || die "Choix invalide"
  printf '%s\n' "$cands" | awk -F'\t' -v c="$choice" 'NR == c { printf "%s", $1 }'
}

# repo_effects DOSSIER COMPTE — ce qui s'applique désormais au dépôt
repo_effects() {
  local d="$1" acc="$2" casq email sign
  email="$(git -C "$d" config user.email 2>/dev/null)"
  sign="$(git -C "$d" config --bool commit.gpgsign 2>/dev/null)"
  info "  ${C_D}Compte${C_Z}     $acc"
  [ -n "$email" ] || email="(pas d’email : git refusera de commiter)"
  info "  ${C_D}Identité${C_Z}   $email"
  info "  ${C_D}Signature${C_Z}  $([ "$sign" = true ] && echo "commits signés" || echo "non signés")"
  if brain_enabled; then
    casq="$(casquette_owner "$acc")"
    info "  ${C_D}Casquette${C_Z}  ${casq:-commun}"
  fi
}

cmd_clone() {
  local url="" want="" parsed host path owner acc dir dest
  while [ $# -gt 0 ]; do
    case "$1" in
      --compte|--account) need_arg "$1" "$@"; want="$2"; shift 2 ;;
      -*) die "Option inconnue : $1" ;;
      *) [ -z "$url" ] || die "Usage : dotfiles clone <adresse> [--compte <nom>]"; url="$1"; shift ;;
    esac
  done
  [ -n "$url" ] || die "Usage : dotfiles clone <adresse> [--compte <nom>]"
  parsed="$(parse_repo_url "$url")" || die "Adresse non reconnue : $url (https://hôte/propriétaire/dépôt, git@hôte:propriétaire/dépôt, ou propriétaire/dépôt pour GitHub)"
  host="${parsed%%	*}"; path="${parsed#*	}"; owner="${path%%/*}"
  acc="$(clone_account "$host" "$owner" "$want")" || exit 1
  dir="$(awk -F'\t' -v n="$acc" '$1 == n { print $5 }' "$DOTFILES_ACCOUNTS_TSV")"
  [ -n "$dir" ] || die "Dossier du compte $acc introuvable : dotfiles regen"
  dest="$dir/${path##*/}"
  [ ! -e "$dest" ] || die "Existe déjà : $dest"
  case "$url" in https://*) ;; *) info "  ${C_D}Cloné en https (jeton du trousseau) : https://$host/$path.git${C_Z}" ;; esac
  # Depuis le dossier du compte : l'assistant d'identifiants choisit le jeton d'après le dossier courant
  (cd "$dir" && git clone "https://$host/$path.git" "$dest") || die "Clone impossible"
  ok "Cloné dans $dest"
  repo_effects "$dest" "$acc"
  [ ! -d "$dest/.husky" ] || info "  ${C_D}Ce dépôt a des hooks husky, inactifs tant qu'ils ne sont pas activés : dotfiles hooks activer $dest${C_Z}"
}

cmd_move() {
  local src="" acc="" yes=0 top dir dest remote rhost dirty unpushed stash
  while [ $# -gt 0 ]; do
    case "$1" in
      -y|--yes) yes=1; shift ;;
      -*) die "Option inconnue : $1" ;;
      *) if [ -z "$src" ]; then src="$1"; elif [ -z "$acc" ]; then acc="$1"; else die "Usage : dotfiles move <dossier> <compte> [-y]"; fi; shift ;;
    esac
  done
  [ -n "$src" ] && [ -n "$acc" ] || die "Usage : dotfiles move <dossier> <compte> [-y]"
  [ -d "$src" ] || die "Dossier introuvable : $src"
  top="$(git -C "$src" rev-parse --show-toplevel 2>/dev/null)" || die "Pas un dépôt git : $src"
  [ "$(cd "$src" && pwd -P)" = "$(cd "$top" && pwd -P)" ] || die "$src est dans un dépôt : donne sa racine ($top)"
  dir="$(awk -F'\t' -v n="$acc" '$1 == n && ($2 == "github" || $2 == "gitlab") { print $5 }' "$DOTFILES_ACCOUNTS_TSV" 2>/dev/null)"
  [ -n "$dir" ] || die "Compte git inconnu : $acc (dotfiles account list)"
  top="$(cd "$top" && pwd -P)"
  case "$top/" in "$dir/"*) die "Déjà dans le dossier de $acc" ;; esac
  dest="$dir/${top##*/}"
  [ ! -e "$dest" ] || die "Existe déjà : $dest"
  remote="$(git -C "$top" remote get-url origin 2>/dev/null)"
  rhost="$(parse_repo_url "$remote" 2>/dev/null | cut -f1)"
  if [ -n "$rhost" ] && [ "$rhost" != "$(account_field "$acc" 3)" ]; then
    warn "Le dépôt pointe vers $rhost, le compte $acc vers $(account_field "$acc" 3) : le jeton ne conviendra pas"
  fi
  dirty="$(git -C "$top" status --porcelain 2>/dev/null | grep -c .)"
  unpushed="$(git -C "$top" for-each-ref --format='%(upstream)|%(upstream:track)' refs/heads 2>/dev/null | awk -F'|' '$1 == "" || $2 ~ /ahead/ { n++ } END { print n + 0 }')"
  stash="$(git -C "$top" stash list 2>/dev/null | grep -c .)"
  info "  $top → $dest"
  if [ "$dirty$unpushed$stash" != 000 ]; then
    warn "Travail en cours : $(pl "$dirty" "fichier modifié" "fichiers modifiés"), $(pl "$unpushed" "branche non poussée" "branches non poussées"), $stash stash (déplacé tel quel ; les prochains commits prendront l'identité de $acc)"
  fi
  if [ $yes = 0 ] && ! ask_yn "  Déplacer ?" "$([ "$dirty$unpushed$stash" = 000 ] && echo o || echo n)"; then
    info "  Rien n'est changé."; return 0
  fi
  mv "$top" "$dest" || die "Déplacement impossible"
  ok "Déplacé dans $dest"
  info "  ${C_D}Les commits déjà faits gardent leur ancienne identité.${C_Z}"
  repo_effects "$dest" "$acc"
}

# ── Jeton des agents d'un compte git (ADR 0016) ──────────────────────────────
# agent_migrate [COMPTE] — convertit l'ancien modèle (agent_account = un autre compte) : le jeton de
# ce compte devient <compte>--agent (avec son expiration), l'ancien compte disparaît de la config, du
# trousseau et des casquettes, son dossier est supprimé s'il est vide. Sans le trousseau : rien ne change.
agent_migrate() {
  local only="${1:-}" a old tok exp dir casq n=0
  for a in $(toml_accounts | awk -F'\t' '$2 == "github" || $2 == "gitlab" { print $1 }'); do
    [ -z "$only" ] || [ "$a" = "$only" ] || continue
    old="$(account_agent_account "$a")"; [ -n "$old" ] || continue
    if ! agent_account_ok "$a" "$old" || ! tok="$(kc_get "$old" 2>/dev/null)"; then
      warn "$a : ancien compte agent « $old » illisible (trousseau verrouillé ?) : rien n'est changé → secret unlock, puis dotfiles account agent $a"
      continue
    fi
    kc_set "$a$AGENT_SUFFIX" "$tok" && [ "$(kc_get "$a$AGENT_SUFFIX")" = "$tok" ] \
      || { warn "$a : écriture de $a$AGENT_SUFFIX impossible : rien n'est changé"; continue; }
    exp="$(expiry_get "$old")"; expiry_set "$a$AGENT_SUFFIX" "${exp:-none}"
    toml_set_key account "$a" agent on && toml_set_key account "$a" agent_account "" || { warn "$a : config non modifiée"; continue; }
    casq="$(casquette_owner "$old")"
    toml_remove_block account "$old"; kc_del_all "$old" >/dev/null 2>&1; expiry_del "$old"
    if brain_enabled && [ -n "$casq" ]; then brain_casq_run casquette forget "$casq" "$old" >/dev/null 2>&1 || true; fi
    dir="$(workspace_root)/$old"
    if [ -d "$dir" ] && rmdir "$dir" 2>/dev/null; then :; elif [ -d "$dir" ]; then warn "Dossier $dir non vide, gardé : regarde ce qu'il contient avant de le supprimer"; fi
    ok "$a : le jeton de $old devient celui de ses agents ($a$AGENT_SUFFIX) ; le compte $old est retiré"
    n=$((n + 1))
  done
  [ $n = 0 ] || return 0; return 1
}
cmd_account_agent() {
  local name="${1:-}" rm=0 type
  # dotfiles update l'appelle : conversion de l'ancien modèle, sans rien demander (ADR 0016)
  if [ "$name" = --migrer ]; then agent_migrate && dotfiles_apply >/dev/null; return 0; fi
  case "${2:-}" in --retirer|--remove) rm=1 ;; "") ;; *) die "Usage : dotfiles account agent <compte> [--retirer]" ;; esac
  [ -n "$name" ] || die "Usage : dotfiles account agent <compte> [--retirer]"
  account_exists "$name" || die "Compte inconnu : $name"
  type="$(account_field "$name" 2)"
  case "$type" in github|gitlab) ;; *) die "$name n'est pas un compte git : seuls GitHub et GitLab ont un jeton pour les agents" ;; esac
  # Ancien modèle (un second compte) : on le convertit, sans ressaisie
  if [ -n "$(account_agent_account "$name")" ]; then agent_migrate "$name" && dotfiles_apply; return; fi
  if [ $rm = 1 ]; then
    account_has_agent "$name" || { info "  $name n'a pas de jeton pour les agents."; return 0; }
    ask_yn "Retirer le jeton des agents de $name ? (les agents n'auront plus aucun jeton dans ses dossiers ; révoque-le aussi chez l'hébergeur)" n || { info "  Annulé."; return 0; }
    kc_del_all "$name$AGENT_SUFFIX" >/dev/null 2>&1; expiry_del "$name$AGENT_SUFFIX"
    toml_set_key account "$name" agent "" || die "Modification impossible"
    ok "Jeton des agents de $name retiré  ${C_D}(révoque-le : $(token_revoke_url "$type" "$(account_field "$name" 3)"))${C_Z}"
    dotfiles_apply; return
  fi
  section "Jeton des agents de $name" "les agents IA l'utilisent à la place du tien, dans les mêmes dossiers"
  info "  Crée un jeton réduit (dépôts choisis, lecture ou écriture du code seulement) : $(token_new_url "$name" "$type" "$(account_field "$name" 3)" "")"
  "$HOME/.local/bin/secret" set "$name$AGENT_SUFFIX" || die "Jeton non enregistré"
  toml_set_key account "$name" agent on || die "Modification impossible"
  ok "Les agents utiliseront ce jeton dans les dossiers de $name ; jamais le tien, même s'il manque"
  dotfiles_apply
}

cmd_account_remove() {
  local name="${1:-}"
  if [ -z "$name" ]; then
    # shellcheck disable=SC2046
    interactive && [ -n "$(toml_accounts)" ] && choose name "Compte à retirer" $(toml_accounts | cut -f1) || die "Usage : dotfiles account remove <nom>"
  fi
  account_exists "$name" || die "Compte inconnu : $name"
  local type users dir=""
  type="$(account_field "$name" 2)"
  users="$(toml_tools | awk -F'\t' -v n="$name" '$3 == n { printf "%s ", $1 }')"
  [ -z "$users" ] || die "Clé utilisée par : $users→ retire d'abord l'outil (dotfiles tool remove …)"
  users="$(toml_accounts | awk -F'\t' -v n="$name" '$9 == n { printf "%s ", $1 }')"
  [ -z "$users" ] || die "Dossier utilisé par le registre : $users→ retire-le d'abord (dotfiles account remove …)"
  # Compte agent d'un autre compte : ses agents perdraient leur jeton réduit sans le dire
  local a; users=""
  for a in $(toml_accounts | cut -f1); do [ "$(account_agent_account "$a")" = "$name" ] && users="$users$a "; done
  [ -z "$users" ] || die "Ancien compte agent de : $users→ dotfiles account agent <compte> le convertit en jeton des agents de ce compte (ADR 0016)"
  [ -f "$DOTFILES_ACCOUNTS_TSV" ] && dir="$(awk -F'\t' -v n="$name" '$1 == n { print $5 }' "$DOTFILES_ACCOUNTS_TSV")"
  case "$type" in github|gitlab) [ -n "$dir" ] || dir="$(workspace_root)/$name" ;; *) dir="" ;; esac
  # Garde-fou : on ne supprime qu'un sous-dossier direct du dossier de travail
  if [ -n "$dir" ]; then
    local root root_phys; root="$(workspace_root)"; root_phys="$(cd "$root" 2>/dev/null && pwd -P)"
    case "$dir" in
      */../*|*/..) dir="" ;;
      "$root/$name"|"$root_phys/$name") ;;
      *) warn "Dossier $dir hors de $root : il ne sera pas proposé à la suppression"; dir="" ;;
    esac
  fi

  ask_yn "Retirer le compte $name (config + jeton du trousseau) ?" n || { info "Annulé."; return 0; }
  toml_remove_block account "$name"
  kc_del_all "$name"; expiry_del "$name"
  kc_del_all "$name$AGENT_SUFFIX" >/dev/null 2>&1; expiry_del "$name$AGENT_SUFFIX"   # le jeton de ses agents (ADR 0016)
  ok "Config et jeton de $name retirés (sauvegarde de la config : chezmoi.toml.bak)"
  if [ "$(data_get gateway_default)" = "$name" ]; then data_set gateway_default '""'; info "  C'était le compte IA par défaut : retiré (dotfiles ia default <compte>)"; fi
  if brain_enabled && [ -z "${DOTFILES_QUITTING:-}" ] && [ -n "$(casquette_owner "$name")" ]; then
    info "  Toujours cité par la casquette $(casquette_owner "$name") (tes autres Macs l'ont peut-être) : dotfiles set account $name casquette \"\" pour l'en retirer"
  fi

  if [ -n "$dir" ] && [ -d "$dir" ]; then
    local n
    if ask_yn "Supprimer aussi le dossier $dir ?" n; then
      info "  Analyse des dépôts…"
      local report; report="$(mktemp)"
      n="$(repo_report "$dir" 2>"$report")"
      if [ -s "$report" ]; then
        warn "Travail qui n'existe que sur ce Mac :"
        cat "$report" >&2
      fi
      rm -f "$report"
      info "  $(pl "$n" dépôt dépôts) dans le dossier."
      local confirm
      printf '  Tape « %s » pour confirmer la suppression définitive : ' "$name"
      IFS= read -r confirm || confirm=""
      if [ "$confirm" = "$name" ]; then
        rm -rf "$dir" && ok "Dossier $dir supprimé"
      else
        info "  Confirmation incorrecte : dossier conservé."
      fi
    else
      ok "Dossier $dir conservé"
    fi
  fi
  # Clé de signature (dotfiles sign on) : proposée à la suppression avec sa phrase de passe (#201).
  # Au départ d'une casquette (casquette quitter), on la supprime par défaut.
  local key; key="$(sign_key "$name")"
  if [ -f "$key" ]; then
    local def=n; [ -z "${DOTFILES_QUITTING:-}" ] || def=o
    if ask_yn "Supprimer aussi sa clé de signature et sa phrase de passe ? (retire-la aussi chez l'hébergeur)" "$def"; then
      rm -f "$key" "$key.pub"; kc_del_all "sign-$name" >/dev/null 2>&1; ok "Clé de signature supprimée"
    else
      ok "Clé de signature conservée : $key"
    fi
  fi
  dotfiles_apply
}

# ── Commits signés (clé SSH par compte) ──────────────────────────────────────
# Une clé ed25519 par compte git (~/.ssh/dotfiles-sign-<compte>), chiffrée par une
# phrase de passe aléatoire rangée dans le trousseau (secret « sign-<compte> »).
# git signe via dotfiles-ssh-sign, qui fournit la phrase de passe à ssh-keygen :
# rien à taper. Marche avec le transport HTTPS : la clé ne sert qu'à signer.
sign_hint() { # sign_hint COMPTE — où déclarer la clé publique
  local t h; t="$(account_field "$1" 2)"; h="$(account_field "$1" 3)"
  case "$t" in
    github) [ -n "$h" ] || h=github.com
      info "  → Déclare-la sur https://$h/settings/ssh/new, type « Signing Key »" ;;
    gitlab) info "  → Déclare-la sur https://$h/-/user_settings/ssh_keys, usage « Signing »" ;;
  esac
}

# sign_create COMPTE — crée la clé si besoin, active la signature (sans apply)
sign_create() {
  local name="$1" t email key sec pass
  t="$(account_field "$name" 2)"
  case "$t" in github|gitlab) ;; "") die "Compte inconnu : $name" ;; *) die "$name n'est pas un compte git (github ou gitlab)" ;; esac
  email="$(account_field "$name" 5)"; [ -n "$email" ] || die "$name n'a pas d'email de commit"
  key="$(sign_key "$name")"; sec="sign-$name"
  valid_name "$sec" || die "Nom de compte trop long pour une clé de signature"
  if [ -f "$key" ]; then
    kc_get "$sec" >/dev/null 2>&1 || die "$key existe, mais sa phrase de passe n'est pas dans le trousseau (verrouillé ? → secret unlock)"
    ok "Clé de signature existante : $key"
  else
    pass="$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | head -c 40)"
    [ ${#pass} = 40 ] || die "Phrase de passe aléatoire impossible"
    kc_set "$sec" "$pass" && [ "$(kc_get "$sec")" = "$pass" ] || die "Écriture dans le trousseau impossible (verrouillé ? → secret unlock)"
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
    if ! SSH_ASKPASS="$HOME/.local/bin/dotfiles-ssh-askpass" SSH_ASKPASS_REQUIRE=force DISPLAY="${DISPLAY:-dotfiles}" \
         DOTFILES_SIGN_SECRET="$sec" "${DOTFILES_SSH_KEYGEN:-ssh-keygen}" -q -t ed25519 -C "$email (dotfiles $name)" -f "$key" </dev/null; then
      kc_del_all "$sec" >/dev/null 2>&1; rm -f "$key" "$key.pub"; die "Création de la clé impossible (ssh-keygen)"
    fi
    ok "Clé de signature créée : $key ${C_D}(phrase de passe dans le trousseau)${C_Z}"
  fi
  toml_set_key account "$name" sign on || die "Mise à jour de la config impossible"
  info "  Clé publique de $name :"
  info "    $(cat "$key.pub")"
  command -v pbcopy >/dev/null 2>&1 && pbcopy < "$key.pub" && info "  ${C_D}(copiée dans le presse-papiers)${C_Z}"
  sign_hint "$name"
}

cmd_sign() {
  local action="${1:-}" name="${2:-}" key
  ensure_config
  case "$action" in
    on)
      [ -n "$name" ] || die "Usage : dotfiles sign on <compte>"
      sign_create "$name"; dotfiles_apply >/dev/null || die "chezmoi apply a échoué"
      ok "Commits et tags de $name signés à partir de maintenant"
      info "  ${C_D}Tant que la clé n'est pas déclarée, l'hébergeur affiche « Unverified ».${C_Z}" ;;
    off)
      [ -n "$name" ] || die "Usage : dotfiles sign off <compte>"
      [ "$(account_field "$name" 12)" = on ] || die "$name ne signe pas ses commits"
      toml_set_key account "$name" sign "" || die "Mise à jour de la config impossible"
      dotfiles_apply >/dev/null || die "chezmoi apply a échoué"
      ok "Commits de $name plus signés"
      key="$(sign_key "$name")"
      if [ -f "$key" ] && ask_yn "  Supprimer aussi la clé et sa phrase de passe ? (pense à la retirer chez l'hébergeur)" n; then
        rm -f "$key" "$key.pub"; kc_del_all "sign-$name" >/dev/null 2>&1; ok "Clé supprimée"
      fi ;;
    list|ls|"")
      local rows; rows="$(toml_accounts | awk -F'\t' '$2 == "github" || $2 == "gitlab"')"
      section "Signature des commits" "$(printf '%s\n' "$rows" | grep -c .)"
      [ -n "$rows" ] || { empty "Aucun compte git. → dotfiles account add"; return 0; }
      { printf 'COMPTE\tSIGNATURE\tCLÉ\n'
      printf '%s\n' "$rows" | while IFS= read -r line; do
        local n s k st
        n="$(printf '%s' "$line" | cut -f1)"; s="$(printf '%s' "$line" | cut -f12)"; k="$(sign_key "$n")"
        if [ "$s" = on ]; then st=activée; else st=non; fi
        if [ -f "$k.pub" ]; then k="$(${DOTFILES_SSH_KEYGEN:-ssh-keygen} -l -f "$k.pub" 2>/dev/null | awk '{ print $2 }')"
        elif [ "$s" = on ]; then k="absente sur ce Mac → dotfiles sign on $n"; else k="-"; fi
        printf '%s\t%s\t%s\n' "$n" "$st" "$k"
      done; } | table ;;
    *) die "Usage : dotfiles sign on|off <compte>, ou dotfiles sign list" ;;
  esac
}

# ── Renouveler un jeton (#209) ───────────────────────────────────────────────
# GitLab : rotation par l'API (POST …/personal_access_tokens/self/rotate, droit api ou
# self_rotate) : nouveau jeton aux mêmes droits, l'ancien révoqué aussitôt ; le nouveau va
# directement au trousseau, sans jamais être affiché. GitHub (pas d'API de rotation des jetons
# personnels), ou GitLab sans ce droit : page de création pré-remplie, saisie masquée, test,
# puis rappel de révoquer l'ancien.
token_new_url() { # token_new_url COMPTE TYPE HÔTE [DROITS] [JOURS] — page de création d'un jeton, pré-remplie
  local name="$1" type="$2" host="$3" scopes="$4" days="${5:-90}"
  case "$type" in
    gitlab) printf 'https://%s/-/user_settings/personal_access_tokens?name=dotfiles-%s&scopes=%s' "$host" "$name" "${scopes:-read_repository,write_repository,self_rotate}" ;;
    github) local base="https://github.com"; [ -z "$host" ] || [ "$host" = github.com ] || base="https://$host"
      if kc_get "$name" 2>/dev/null | grep -q '^github_pat_'; then
        # Fine-grained : page de création pré-remplie par paramètres d'URL (GitHub, 08/2025) : nom, propriétaire,
        # durée (90 jours, ou celle de --expires), et les droits dont git et gh ont besoin. Les dépôts restent à choisir.
        local owner; owner="$(account_field "$(secret_base "$name")" 4)"
        printf '%s/settings/personal-access-tokens/new?name=dotfiles-%s&description=Renouvel%%C3%%A9+par+dotfiles&expires_in=%s%s&contents=write&pull_requests=write&issues=write' \
          "$base" "$(printf '%s' "$name" | cut -c1-31)" "$days" "${owner:+&target_name=$owner}"
      else printf '%s/settings/tokens/new?description=dotfiles-%s&scopes=%s' "$base" "$name" "${scopes:-repo}"; fi ;;
  esac
}
token_guided() { # token_guided COMPTE TYPE HÔTE DROITS [EXPIRATION] — renouvellement à la main, guidé
  local name="$1" type="$2" host="$3" scopes="$4" exp="${5:-}" days="" url
  [ -z "$exp" ] || days="$(days_until "$exp")"
  url="$(token_new_url "$name" "$type" "$host" "$scopes" "$days")"
  info "  1. Crée le nouveau jeton (mêmes droits) : $url"
  case "$url" in
    */personal-access-tokens/new*) info "     ${C_D}Nom, durée (${days:-90} jours) et droits sont pré-remplis ; choisis les dépôts (« Repository access »), puis vérifie les droits${C_Z}" ;;
    *) [ -z "$exp" ] || info "     ${C_D}Choisis l'expiration sur la page ($exp) : elle ne se pré-remplit pas pour ce type de jeton${C_Z}" ;;
  esac
  command -v open >/dev/null 2>&1 && open "$url" >/dev/null 2>&1
  info "  2. Colle-le ici (saisie masquée) :"
  "$HOME/.local/bin/secret" set "$name" || die "Jeton non enregistré : l'ancien reste en place"
  check_token "$name" "$type" "$host" ""
  info "  3. Révoque l'ancien : $(token_revoke_url "$type" "$host")"
}

# ── dotfiles incident (#210) : un jeton a peut-être fuité ────────────────────
# Verrouiller tout, voir qui a lu les jetons, révoquer et remplacer un par un (avec accord), reverrouiller.
cmd_incident() {
  local names="" a t h casq since n=0 done_list="" left=""
  for a in "$@"; do
    case "$a" in -*) die "Usage : dotfiles incident [<compte>…]" ;; esac
    account_exists "$(secret_base "$a")" || die "Compte inconnu : $a"
    names="$names $a"
  done
  if [ -z "$names" ]; then
    names="$(toml_accounts | awk -F'\t' '$2 ~ /^(github|gitlab|litellm|bedrock|ghcr)$/ { print $1 }')"
    for a in $names; do account_has_agent "$a" && names="$names $a$AGENT_SUFFIX"; done   # et le jeton de ses agents
  fi
  [ -n "$names" ] || die "Aucun compte avec un jeton"
  printf '  %s%sMode incident%s  %sun jeton a peut-être fuité%s\n' "$C_B" "$C_R" "$C_Z" "$C_D" "$C_Z"

  section "1. Trousseaux verrouillés" "plus aucun agent ne lit de jeton sans ton mot de passe"
  "$HOME/.local/bin/secret" lock 2>&1 | sed 's/^/  /'

  section "2. Jetons concernés"
  since="$(date -v-7d +%Y-%m-%d 2>/dev/null || date -d '-7 days' +%Y-%m-%d)"
  for a in $names; do
    t="$(account_field "$(secret_base "$a")" 2)"; h="$(account_field "$(secret_base "$a")" 3)"
    info "  ${C_B}$a${C_Z} ${C_D}($t)${C_Z}  révocation : $(token_revoke_url "$t" "$h")"
    if [ -f "$DOTFILES_ACCESS_LOG" ]; then
      awk -F'\t' -v n="$a" -v s="$since" 'substr($1, 1, 10) >= s && $2 == n { c[$3]++; last[$3] = substr($1, 1, 16) }
        END { for (w in c) printf "      lu par %s : %d fois sur 7 jours (dernière : %s)\n", w, c[w], last[w] }' "$DOTFILES_ACCESS_LOG"
    fi
  done
  info "  ${C_D}Le détail : secret journal --semaine${C_Z}"

  section "3. Révoquer et remplacer" "un par un, avec ton accord ; le trousseau s'ouvre avec ton mot de passe"
  for a in $names; do
    t="$(account_field "$(secret_base "$a")" 2)"; h="$(account_field "$(secret_base "$a")" 3)"
    if ! ask_yn "  $a : révoquer l'ancien jeton et en mettre un nouveau ?" o; then left="$left $a"; continue; fi
    casq="$(casquette_owner "$(secret_base "$a")" 2>/dev/null)"
    if casquettes_active && [ -n "$casq" ]; then "$HOME/.local/bin/secret" unlock "$casq" >/dev/null 2>&1
    else "$HOME/.local/bin/secret" unlock >/dev/null 2>&1; fi
    case "$t" in
      github|gitlab)
        # GitLab : rotation (l'ancien est révoqué au même moment) ; GitHub : renouvellement guidé
        if ( cmd_token renew "$a" ); then done_list="$done_list $a"; else left="$left $a"; fi ;;
      *)
        info "  1. Révoque-le : $(token_revoke_url "$t" "$h")"
        info "  2. Colle le nouveau (saisie masquée) :"
        if "$HOME/.local/bin/secret" set "$a"; then done_list="$done_list $a"; else left="$left $a"; fi ;;
    esac
    n=$((n + 1))
  done

  section "4. Trousseaux reverrouillés"
  "$HOME/.local/bin/secret" lock 2>&1 | sed 's/^/  /'
  info ""
  [ -z "$done_list" ] || ok "Remplacés :$done_list"
  [ -z "$left" ] || warn "Pas encore remplacés :$left → dotfiles incident$left"
  info "  ${C_D}Ensuite : regarde l'activité chez l'hébergeur (GitHub : https://github.com/settings/security-log ; GitLab : page « Journal d'authentification » de ton profil), et docs/incident.md${C_Z}"
}

cmd_token() {
  local action="${1:-}" name="${2:-}" exp="" type host tok scopes="" hi resp code body new newexp
  case "$action" in renew|rotate) ;; *) die "Usage : dotfiles token renew <compte> [--expires AAAA-MM-JJ]" ;; esac
  if [ -z "$name" ]; then
    # shellcheck disable=SC2046
    interactive && choose name "Jeton à renouveler" $(toml_accounts | awk -F'\t' '$2 == "github" || $2 == "gitlab" { print $1 }') \
      || die "Usage : dotfiles token renew <compte> [--expires AAAA-MM-JJ]"
  fi
  shift 2 2>/dev/null || shift $#
  while [ $# -gt 0 ]; do case "$1" in --expires) need_arg "$1" "$@"; exp="$2"; shift 2 ;; *) die "Option inconnue : $1" ;; esac; done
  # Jeton des agents : « token renew <compte>--agent » (le menu l'appelle ainsi) ; type et hôte de son compte
  account_exists "$(secret_base "$name")" || die "Compte inconnu : $name"
  case "$name" in *"$AGENT_SUFFIX") account_has_agent "$(secret_base "$name")" || die "$(secret_base "$name") n'a pas de jeton pour les agents → dotfiles account agent $(secret_base "$name")" ;; esac
  type="$(account_field "$(secret_base "$name")" 2)"; host="$(account_field "$(secret_base "$name")" 3)"
  case "$type" in github|gitlab) ;; *) die "$name ($type) : renouvelle-le chez $(token_revoke_url "$type" "$host"), puis secret set $name" ;; esac
  tok="$(kc_get "$name")" || die "$name : jeton absent ou trousseau verrouillé → secret unlock"
  hi="$(printf '%s\n' "$tok" | token_host_info "$type" "$host")" && scopes="${hi#*	}"
  if [ "$type" = github ]; then
    if [ -n "$exp" ]; then
      valid_date "$exp" || die "Date invalide : $exp (format AAAA-MM-JJ)"
      [ "$(days_until "$exp")" -ge 1 ] || die "Date passée : $exp"
      [ "$(days_until "$exp")" -le 366 ] || die "GitHub limite un jeton à 366 jours : $exp est trop loin"
    fi
    section "Renouveler le jeton de $name" "GitHub : pas de rotation par l'API, renouvellement guidé"
    token_guided "$name" "$type" "$host" "$scopes" "$exp"; return
  fi
  [ -n "$exp" ] || exp="$(date_plus_days 90)"
  valid_date "$exp" || die "Date invalide : $exp (format AAAA-MM-JJ)"
  section "Renouveler le jeton de $name" "$host"
  ask_yn "Nouveau jeton aux mêmes droits, qui expire $(when_date "$exp") ; l'ancien est révoqué aussitôt. Continuer ?" o || { info "  Annulé."; return 0; }
  resp="$(printf 'PRIVATE-TOKEN: %s\n' "$tok" | curl -s --max-time 15 -X POST -H @- -w '\n%{http_code}' \
    --data "expires_at=$exp" "https://$host/api/v4/personal_access_tokens/self/rotate" 2>/dev/null)"
  code="$(printf '%s\n' "$resp" | tail -1)"; body="$(printf '%s\n' "$resp" | sed '$d')"
  case "$code" in
    200|201)
      new="$(printf '%s' "$body" | jq -r '.token // empty' 2>/dev/null)"; newexp="$(printf '%s' "$body" | jq -r '.expires_at // empty' 2>/dev/null)"
      valid_token "$new" || die "Réponse inattendue de $host : le jeton a peut-être changé. Vérifie sur $(token_revoke_url gitlab "$host"), puis secret set $name"
      # Le nouveau jeton n'existe qu'ici : deux essais d'écriture, jamais d'affichage
      kc_set "$name" "$new" || kc_set "$name" "$new" \
        || die "Nouveau jeton non enregistré, et l'ancien est révoqué : crée-en un sur $(token_new_url "$name" gitlab "$host" "$scopes"), puis secret set $name"
      [ -z "$newexp" ] || expiry_set "$name" "$newexp"
      ok "Nouveau jeton rangé au trousseau, jamais affiché ; l'ancien est révoqué${newexp:+ (expire le $newexp)}"
      check_token "$name" "$type" "$host" "" ;;
    401) die "$name : jeton refusé par $host (déjà expiré ou révoqué) → secret set $name" ;;
    403|404)
      warn "$host refuse la rotation : le jeton n'a ni le droit api ni self_rotate (ou GitLab est antérieur à la 16.10)"
      info "  Pour la prochaine fois, ajoute self_rotate au nouveau jeton : la rotation se fera alors sans navigateur."
      token_guided "$name" "$type" "$host" "${scopes:+$scopes,}self_rotate" ;;
    5??) die "$host : serveur en erreur ($code), le jeton n'est pas en cause (réseau, VPN ou panne) : rien n'a changé, réessaie plus tard" ;;
    *) die "$host injoignable ou réponse inattendue ($code) : rien n'a changé" ;;
  esac
}
