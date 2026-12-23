# shellcheck shell=bash
# dotfiles : modules brain et cockpit.
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── Modules optionnels (ADR 0003) ────────────────────────────────────────────
# Le socle ne dépend d'aucun module. brain : contexte, mémoire et skills partagés,
# dans un dépôt git personnel ; le code vit dans dotfiles-brain (Python).
brain_enabled() { [ "$(data_get brain)" = true ]; }
brain_repo()    { expand_tilde "$(data_get brain_repo)"; }
brain_run() {
  command -v python3 >/dev/null 2>&1 || die "python3 est requis pour le module brain (xcode-select --install)"
  local racc; racc="$(data_get brain_review_account)"
  DOTFILES_BRAIN_REPO="$(data_get brain_repo)" DOTFILES_BRAIN_REMOTE="$(data_get brain_remote)" \
  DOTFILES_BRAIN_ACCOUNT="$(data_get brain_account)" DOTFILES_BRAIN_OWNER="$(data_get brain_owner)" \
  DOTFILES_COCKPIT_ON="$(cockpit_enabled && echo 1)" \
  DOTFILES_REVIEW_RUNNER="$(data_get brain_runner)" DOTFILES_REVIEW_MODEL="$(data_get brain_model)" DOTFILES_REVIEW_ACCOUNT="$racc" \
  DOTFILES_REVIEW_ACCT_TYPE="$([ -n "$racc" ] && account_field "$racc" 2)" DOTFILES_REVIEW_ACCT_URL="$([ -n "$racc" ] && account_field "$racc" 8)" \
  DOTFILES_REVIEW_ACCT_REGION="$([ -n "$racc" ] && account_field "$racc" 7)" \
  DOTFILES_REVIEW_GATEWAYS="$(toml_accounts | awk -F'\t' '$2 == "litellm" || $2 == "bedrock" {
      m = $14; if (m == "") { split($13, a, ","); m = a[1] }; print $1 "\t" $2 "\t" $8 "\t" $7 "\t" m }')" \
  DOTFILES_REVIEW_FOLDERS="$(awk -F'\t' '($2 == "github" || $2 == "gitlab") && $5 != "" { print $1 "\t" $5 }' "$DOTFILES_ACCOUNTS_TSV" 2>/dev/null)" \
    python3 "$HOME/.local/bin/dotfiles-brain" "$@"
}
# Casquettes (ADR 0004) : dotfiles-brain édite casquettes.toml ; ce Mac lui fournit
# ses comptes et la casquette du dossier courant (il ne lit pas la config du socle).
brain_casq_run() {
  DOTFILES_ACCOUNTS="$(toml_accounts | cut -f1,2)" DOTFILES_CASQUETTE_HERE="$(casquette_here 2>/dev/null)" brain_run "$@"
  local rc=$?; _CASQ_LOADED=0; return $rc   # casquettes.toml a pu changer : relire au besoin
}
# Après un changement de casquette : le jeton reste où il est, jusqu'à secret migrate
casquette_hint_move() {
  local want kc c
  casquettes_active || return 0
  want="$(cd / && kc_targets "$1" | head -1 | cut -f1)"
  _kc_get_in "$want" "$1" >/dev/null 2>&1 && return 0
  for kc in $(for c in $(casquette_names) commun; do kc_file "$c"; echo; done) "$DOTFILES_KEYCHAIN"; do
    [ "$kc" != "$want" ] && kc_exists "$kc" && _kc_get_in "$kc" "$1" >/dev/null 2>&1 || continue
    info "  Son jeton est encore dans ${kc%.keychain-db} : secret migrate le range dans ${want%.keychain-db}"; return 0
  done
}
# token_revoke_url TYPE HÔTE — page où révoquer un jeton à la main
token_revoke_url() {
  case "$1" in
    github|ghcr) if [ "$2" = github.com ] || [ "$1" = ghcr ]; then echo "https://github.com/settings/personal-access-tokens (fine-grained) ou https://github.com/settings/tokens (classic)"
                 else echo "https://$2/settings/tokens"; fi ;;
    gitlab)  echo "https://$2/-/user_settings/personal_access_tokens" ;;
    litellm|bedrock) echo "auprès de l'administrateur de la passerelle (ou dans sa console)" ;;
    *) echo "chez le service qui l'a émis" ;;
  esac
}

# token_revoke_api COMPTE — révoque le jeton chez l'hébergeur quand son API le permet (GitLab : le jeton
# se révoque lui-même). 0 = révoqué, 1 = refusé, 2 = pas d'API pour ce type.
token_revoke_api() {
  local name="$1" type host tok code
  type="$(account_field "$(secret_base "$name")" 2)"; host="$(account_field "$(secret_base "$name")" 3)"
  [ "$type" = gitlab ] || return 2
  tok="$(kc_get "$name")" || return 1
  code="$(printf 'PRIVATE-TOKEN: %s\n' "$tok" | curl -s -o /dev/null -w '%{http_code}' --max-time 10 -X DELETE -H @- \
    "https://$host/api/v4/personal_access_tokens/self" 2>/dev/null)"
  case "$code" in 200|204) return 0 ;; *) return 1 ;; esac
}

# casquette_quit CASQUETTE — quitter une casquette (départ d'une entreprise, #198), élément par
# élément et avec accord : jetons (révocation), comptes, clés de signature, trousseau, contenu du
# dépôt de contexte, puis la casquette. Jamais de passage des comptes à commun.
casquette_quit() {
  local c="$1" js here others a t h removed="" kept="" content choice kcn
  [ -n "$c" ] || die "Usage : dotfiles casquette quitter <nom>"
  js="$(brain_casq_run casquette list --json)" || exit 1
  printf '%s' "$js" | jq -e --arg c "$c" '.casquettes[] | select(.name == $c)' >/dev/null 2>&1 || die "Casquette inconnue : $c"
  here="$(printf '%s' "$js" | jq -r --arg c "$c" '.casquettes[] | select(.name == $c) | .comptes[] | select(.present) | .name')"
  others="$(printf '%s' "$js" | jq -r --arg c "$c" '.casquettes[] | select(.name == $c) | .comptes[] | select(.present | not) | .name' | paste -sd' ' -)"
  content="$(brain_casq_run casquette contenu "$c")"
  printf '  %s%sQuitter la casquette %s%s\n\n' "$C_B" "$C_C" "$c" "$C_Z"
  info "  Sur ce Mac, chaque élément te sera demandé :"
  info "    · comptes : $( [ -n "$here" ] && printf '%s' "$here" | paste -sd' ' - || echo aucun) ${C_D}(révocation du jeton, config, jeton, clé de signature)${C_Z}"
  kcn="$(kc_file "$c")"; ! kc_exists "$kcn" || info "    · trousseau : ${kcn%.keychain-db}"
  [ -z "$content" ] || info "    · dépôt de contexte : $(printf '%s' "$content" | awk -F'\t' '{ printf "%s%s (%s fichier%s)", (NR > 1 ? ", " : ""), $1, $2, ($2 > 1 ? "s" : "") }')"
  [ -z "$others" ] || info "    ${C_D}Comptes de $c sur tes autres Macs : $others (à quitter là-bas aussi)${C_Z}"
  info ""
  ask_yn "  Commencer ?" n || { info "  Rien n'est changé."; return 0; }

  for a in $here; do
    t="$(account_field "$a" 2)"; h="$(account_field "$a" 3)"
    section "Compte $a" "($t, $h)"
    if [ "$t" = gitlab ] && ask_yn "  Révoquer son jeton maintenant chez $h (API GitLab) ?" o; then
      if token_revoke_api "$a"; then ok "Jeton révoqué chez $h"
      else warn "Révocation refusée (jeton déjà révoqué, ou droits insuffisants) → $(token_revoke_url "$t" "$h")"; fi
    else
      info "  → Révoque son jeton : $(token_revoke_url "$t" "$h")"
    fi
    if account_has_agent "$a"; then   # le jeton de ses agents part avec lui (ADR 0016)
      if [ "$t" = gitlab ] && ask_yn "  Révoquer aussi le jeton de ses agents ?" o && token_revoke_api "$a$AGENT_SUFFIX"; then ok "Jeton des agents révoqué"
      else info "  → Révoque aussi le jeton de ses agents : $(token_revoke_url "$t" "$h")"; fi
    fi
    ( DOTFILES_QUITTING=1 cmd_account_remove "$a" ) || true
    if account_exists "$a"; then kept="$kept $a"; continue; fi
    removed="$removed $a"   # sa clé de signature est proposée par account remove (oui par défaut ici)
  done
  # shellcheck disable=SC2086
  [ -z "$removed" ] || brain_casq_run casquette forget "$c" $removed >/dev/null || warn "casquettes.toml non mis à jour : dotfiles casquette list"

  if kc_exists "$(kc_file "$c")"; then
    section "Trousseau"
    if ask_yn "  Supprimer le trousseau $(kc_file "$c") de ce Mac (tous ses secrets) ?" n; then
      "$SECURITY_BIN" delete-keychain "$(kc_file "$c")" 2>/dev/null && ok "Trousseau supprimé" || warn "Suppression impossible : Trousseaux d'accès, ou security delete-keychain $(kc_file "$c")"
    fi
  fi

  if [ -n "$content" ]; then
    section "Dépôt de contexte" "(partagé entre tes Macs)"
    printf '%s\n' "$content" | awk -F'\t' '{ printf "    %s  (%s fichier%s)\n", $1, $2, ($2 > 1 ? "s" : "") }'
    printf '  [a]rchiver dans archives/, [r]etirer, ou [g]arder tel quel ? [g] '
    IFS= read -r choice || choice=""
    case "$choice" in
      a|A) brain_casq_run casquette contenu "$c" archiver ;;
      r|R) brain_casq_run casquette contenu "$c" retirer ;;
      *) info "  Gardé tel quel." ;;
    esac
  fi

  section "Casquette $c"
  if [ -n "$kept$others" ]; then
    warn "Elle reste déclarée : comptes encore rattachés :${kept}${others:+ $others}"
    info "  ${C_D}Sur chaque Mac qui les a : dotfiles casquette quitter $c ; la casquette est retirée quand elle n'en a plus.${C_Z}"
  elif ask_yn "  Retirer la casquette $c (casquettes.toml, avec ses connecteurs) ?" o; then
    brain_casq_run casquette remove "$c" || true
  fi
  "$HOME/.local/bin/dotfiles-generate" >/dev/null 2>&1 && ok "Configs des agents régénérées" || warn "Régénération impossible : dotfiles regen"
  info ""
  info "  ${C_D}À faire à la main : retirer tes clés de signature chez l'hébergeur, vérifier que les jetons sont bien révoqués.${C_Z}"
}

cmd_casquette() {
  brain_enabled || die "Les casquettes demandent le module brain (dotfiles module add brain)"
  case "${1:-list}" in
    list|ls)
      brain_casq_run casquette "$@" || exit 1
      [ "${2:-}" = --json ] && return 0
      casquettes_active || return 0
      # Trousseaux de ce Mac (ils ne voyagent pas)
      local c miss=""
      for c in $(casquette_names) commun; do kc_exists "$(kc_file "$c")" || miss="$miss $c"; done
      if [ -n "$miss" ]; then warn "Trousseau absent pour :$miss → secret init"
      else ok "Un trousseau par casquette sur ce Mac"; fi ;;
    add|remove|rm) brain_casq_run casquette "$@" && invite_casquettes_write ;;
    quitter|quit|leave) casquette_quit "${2:-}"; invite_casquettes_write ;;
    *) die "Usage : dotfiles casquette list [--json] | add <nom> | remove <nom> | quitter <nom>" ;;
  esac
}

# Dossier du dépôt de contexte en mode local : hors des dossiers de comptes git.
# brain remote le range dans le dossier du compte quand on le relie à un dépôt distant.
BRAIN_LOCAL_DIR="$HOME/.local/share/dotfiles/context"

# brain_pick_remote : choix du compte git (_BA_ACC) et validation de l'adresse (remote) ;
# le compte a accès au dépôt distant : le clone va dans son dossier (~/workspace/<compte>/<dépôt>).
brain_pick_remote() {
  local accounts host acc="$1"
  accounts="$(toml_accounts | awk -F'\t' '$2 == "github" || $2 == "gitlab" { print $1 }')"
  [ -n "$accounts" ] || die "Ajoute d'abord le compte git qui a accès à ton dépôt de contexte : dotfiles account add"
  [ -n "$acc" ] || acc="$(data_get brain_account)"
  if [ -z "$acc" ]; then
    info "  Comptes git : $(printf '%s' "$accounts" | paste -sd, - | sed 's/,/, /g')"
    ask acc "Compte qui a accès au dépôt de contexte" "$(printf '%s\n' "$accounts" | head -1)"
  fi
  printf '%s\n' "$accounts" | grep -qxF "$acc" || die "Compte git inconnu : $acc"
  case "$remote" in
    https://*) valid_url "$remote" || die "Adresse refusée : $remote" ;;
    /*|file://*) ;;   # dépôt local (tests, miroir)
    *) die "Adresse refusée : https://… attendu ($remote)" ;;
  esac
  no_ctrl "$remote" || die "Adresse refusée"
  _BA_ACC="$acc"
  _BA_PATH="$(workspace_root)/$acc/$(brain_repo_name "$remote")"
}
brain_repo_name() { local n; n="$(basename "${1%/}" .git)"; valid_name "$n" && printf '%s' "$n" || printf 'context'; }

# brain_add [--account COMPTE] [--remote ADRESSE] [--local] [--casquette NOM]
# Sans adresse : dépôt local, créé et rempli du modèle de départ. Avec : le dépôt distant
# (même vide) est cloné ; un dépôt vide reçoit le modèle.
brain_add() {
  local acc="" remote="" casq="" force_local=0 path _BA_ACC="" _BA_PATH=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --account) need_arg "$1" "$@"; acc="$2"; shift 2 ;;
      --remote)  need_arg "$1" "$@"; remote="$2"; shift 2 ;;
      --casquette) need_arg "$1" "$@"; casq="$2"; shift 2 ;;
      --local) force_local=1; shift ;;
      *) die "Option inconnue : $1" ;;
    esac
  done
  ensure_config
  command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null \
    || die "Le module brain demande Python 3.9 ou plus (xcode-select --install)"
  if [ -n "$remote" ] && [ -n "$(data_get brain_repo)" ] && [ -z "$(data_get brain_remote)" ]; then
    die "Un dépôt de contexte local existe déjà ($(data_get brain_repo)) : dotfiles brain remote $remote le relie à ce dépôt distant"
  fi
  [ -n "$remote" ] || remote="$(data_get brain_remote)"
  if [ -z "$remote" ] && [ $force_local = 0 ] && [ -z "$(data_get brain_repo)" ]; then
    info "  Dépôt git distant (privé) : sauvegarde et synchronisation entre tes Mac. Sans lui, tout reste sur ce Mac."
    ask remote "Adresse du dépôt distant (vide = local seulement)" ""
  fi
  if [ -n "$remote" ]; then
    brain_pick_remote "$acc"
    path="$_BA_PATH"
    data_set brain_account "$(toml_quote "$_BA_ACC")"
    data_set brain_remote "$(toml_quote "$remote")"
  else
    path="$(data_get brain_repo)"; [ -n "$path" ] && path="$(expand_tilde "$path")" || path="$BRAIN_LOCAL_DIR"
    data_set brain_remote '""'
  fi
  data_set brain_repo "$(toml_quote "$(printf '%s' "$path" | sed "s|^$HOME/|~/|")")"
  DOTFILES_BRAIN_CASQUETTE="$casq" brain_run init || die "Module brain non activé"
  data_set brain true
  ok "Module brain activé"
  _CASQ_LOADED=0
  # Casquettes déjà déclarées dans le dépôt : un trousseau chacune, puis migration guidée
  if casquettes_active && kc_exists; then
    info "  Casquettes : $(casquette_names | paste -sd, - | sed 's/,/, /g'). Leurs jetons vont dans un trousseau par casquette."
    if [ -t 0 ] && ask_yn "  Créer ces trousseaux et y répartir les secrets de work-secrets maintenant ?" n; then
      "$HOME/.local/bin/secret" init && "$HOME/.local/bin/secret" migrate
    else
      info "  Plus tard : secret init, puis secret migrate (rien n'est déplacé sans ton accord)"
    fi
  fi
}

# dotfiles brain remote <adresse> [--account C] : relie le dépôt local à un dépôt distant (vide),
# puis le range dans le dossier du compte git (identifiants et identité y sont les bons).
cmd_brain_remote() {
  brain_enabled || die "Module brain inactif → dotfiles module add brain"
  local acc="" remote="" _BA_ACC="" _BA_PATH=""
  [ -z "$(data_get brain_remote)" ] || die "Le dépôt de contexte est déjà relié à $(data_get brain_remote)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --account) need_arg "$1" "$@"; acc="$2"; shift 2 ;;
      -*) die "Option inconnue : $1" ;;
      *) [ -z "$remote" ] || die "Une seule adresse attendue"; remote="$1"; shift ;;
    esac
  done
  [ -n "$remote" ] || ask remote "Adresse du dépôt distant (privé, vide)" ""
  [ -n "$remote" ] || die "Usage : dotfiles brain remote <adresse> [--account COMPTE]"
  brain_pick_remote "$acc"
  brain_run attach "$remote" "$_BA_PATH" || die "Passage en mode distant annulé"
  data_set brain_account "$(toml_quote "$_BA_ACC")"
  data_set brain_remote "$(toml_quote "$remote")"
  data_set brain_repo "$(toml_quote "$(printf '%s' "$_BA_PATH" | sed "s|^$HOME/|~/|")")"
  ok "Mode distant activé : $_BA_PATH"
  dotfiles_apply >/dev/null 2>&1 || warn "Configs à régénérer → dotfiles regen"
}

brain_remove() {
  brain_enabled || { info "  Module brain déjà inactif"; return 0; }
  cockpit_enabled && { info "  Le cockpit demande brain : il est retiré aussi"; cockpit_remove; }
  # Sans le module, un seul trousseau est lu : les jetons rangés par casquette y reviennent
  if [ -n "$(casquette_keychains)" ]; then
    if [ -t 0 ] && ask_yn "  Remettre les jetons des trousseaux de casquettes dans $DOTFILES_KEYCHAIN ?" o; then
      "$HOME/.local/bin/secret" migrate --back
    else
      warn "Sans le module, seul $DOTFILES_KEYCHAIN est lu : secret migrate --back y remet les jetons des casquettes"
    fi
  fi
  brain_run uninstall
  data_set brain false
  ok "Module brain désactivé (réactiver : dotfiles module add brain)"
}

# ── Module cockpit (ADR 0005) ────────────────────────────────────────────────
# Interface de gestion du contenu partagé : un serveur Python (dotfiles-cockpit, sur
# 127.0.0.1) et une interface TypeScript compilée à l'activation. Il demande brain :
# il travaille dans son propre clone du dépôt de contexte, par git seulement.
# L'interface est compilée dans COCKPIT_UI, hors du dépôt et hors de home/ : chezmoi
# ne déploie que home/ (.chezmoiroot), les sources de cockpit/ui/ sont lues dans le
# dépôt (sourceDir) à l'activation.
COCKPIT_UI="$HOME/.local/share/dotfiles/cockpit/ui"
cockpit_enabled() { [ "$(data_get cockpit)" = true ]; }
# Les sources : DOTFILES_COCKPIT_SRC les déplace (tests) ; sinon cockpit/ui du dépôt
cockpit_src() { printf '%s' "${DOTFILES_COCKPIT_SRC:-$(repo_dir)/cockpit/ui}"; }
# Empreinte des sources (arbre git de cockpit/ui) : dit si l'interface compilée est périmée
# Empreinte du code du cockpit : l'arbre git de cockpit/ui, ou le numéro de version d'une copie de Homebrew
cockpit_src_stamp() { if repo_brew; then repo_version; else git -C "$(repo_dir)" rev-parse --verify -q "HEAD:cockpit/ui" 2>/dev/null; fi; }

# Interface compilée absente ou plus à jour avec les sources du dépôt (ni l'un ni l'autre sans empreinte git)
cockpit_stale() {
  local stamp; stamp="$(cockpit_src_stamp)"
  [ -n "$stamp" ] || return 1
  [ -f "$COCKPIT_UI/app.js" ] && [ "$stamp" = "$(cat "$COCKPIT_UI/.source" 2>/dev/null)" ] && return 1
  return 0
}

cockpit_prereqs() {
  brain_enabled || die "Le cockpit demande le module brain (dotfiles module add brain)"
  [ -n "$(data_get brain_remote)" ] || die "Le cockpit travaille dans son propre clone du dépôt de contexte : il demande un dépôt distant (dotfiles brain remote <adresse>)"
  command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null \
    || die "Le cockpit demande Python 3.9 ou plus (xcode-select --install)"
  command -v npm >/dev/null 2>&1 || die "npm est requis pour compiler l'interface du cockpit (Node vient de mise : dotfiles runtime add node)"
}

cockpit_add() {
  cockpit_prereqs
  cockpit_build
  data_set cockpit true
  ok "Module cockpit activé : dotfiles cockpit"
}

# Compile l'interface (die au moindre échec : l'appeler dans un sous-shell pour ne pas arrêter l'appelant)
cockpit_build() {
  local src tmp stamp out
  src="$(cockpit_src)"
  [ -f "$src/package.json" ] && [ -d "$src/src" ] || die "Sources de l'interface introuvables : $src (dépôt dotfiles à jour ?)"
  [ -f "$src/package-lock.json" ] || die "$src/package-lock.json absent : la compilation exige un fichier verrou (npm ci). Dans cockpit/ui : npm install --package-lock-only --ignore-scripts, puis commite-le."
  # Compilation hors du dépôt, dans un dossier temporaire : rien ne s'y écrit
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-cockpit.XXXXXX")" || die "Dossier temporaire impossible"
  cp -R "$src/." "$tmp/" || { rm -rf "$tmp"; die "Copie des sources impossible"; }
  info "  Compilation de l'interface (npm ci --ignore-scripts, esbuild)…"
  # npm passe par mise, qui lit le package.json du dossier courant et refuse un dossier inconnu :
  # on ne fait confiance qu'à ce dossier temporaire (chemin réel : /var → /private/var sur macOS)
  tmp="$(cd "$tmp" && pwd -P)"
  if ! (cd "$tmp" && export MISE_TRUSTED_CONFIG_PATHS="$tmp${MISE_TRUSTED_CONFIG_PATHS:+:$MISE_TRUSTED_CONFIG_PATHS}" && npm ci --ignore-scripts --no-audit --no-fund >"$tmp/npm.log" 2>&1 \
        && ./node_modules/.bin/esbuild src/main.ts --bundle --minify --target=es2020 --outfile=dist/app.js >>"$tmp/npm.log" 2>&1); then
    tail -n 8 "$tmp/npm.log" >&2; rm -rf "$tmp"
    die "Compilation de l'interface échouée (npm et accès au registre ?)"
  fi
  [ -s "$tmp/dist/app.js" ] && [ -f "$tmp/static/index.html" ] && [ -f "$tmp/static/app.css" ] || { rm -rf "$tmp"; die "Interface incomplète après compilation"; }
  out="$tmp/out"; mkdir -p "$out"
  cp "$tmp/static/index.html" "$tmp/static/app.css" "$tmp/dist/app.js" "$out/"
  # Polices embarquées (ADR 0010) : les seuls fichiers .woff2 du dossier, les licences restent dans le dépôt
  if [ -d "$tmp/static/fonts" ]; then mkdir -p "$out/fonts" && cp "$tmp/static/fonts/"*.woff2 "$out/fonts/" || { rm -rf "$tmp"; die "Copie des polices impossible"; }; fi
  stamp="$(cockpit_src_stamp)"; [ -n "$stamp" ] && printf '%s\n' "$stamp" > "$out/.source"
  mkdir -p "$(dirname "$COCKPIT_UI")"
  rm -rf "$COCKPIT_UI.old"; [ -d "$COCKPIT_UI" ] && mv "$COCKPIT_UI" "$COCKPIT_UI.old"
  mv "$out" "$COCKPIT_UI" && rm -rf "$COCKPIT_UI.old" "$tmp"
}

cockpit_remove() {
  cockpit_enabled || { info "  Module cockpit déjà inactif"; return 0; }
  data_set cockpit false
  [ -n "$HOME" ] && rm -rf "$COCKPIT_UI"   # l'interface compilée se refait ; le clone du cockpit reste
  ok "Module cockpit désactivé (réactiver : dotfiles module add cockpit)"
}

cmd_cockpit() {
  cockpit_enabled || die "Module cockpit inactif → dotfiles module add cockpit"
  brain_enabled || die "Le cockpit demande le module brain (dotfiles module add brain)"
  [ -n "$(data_get brain_remote)" ] || die "Le cockpit demande un dépôt de contexte distant (dotfiles brain remote <adresse>)"
  command -v python3 >/dev/null 2>&1 || die "python3 est requis pour le cockpit (xcode-select --install)"
  local acc dir inc="" cred="" stamp
  acc="$(data_get brain_account)"; dir="$(dirname "$(brain_repo)")"
  # Le clone du cockpit est hors du dossier du compte : on lui rend l'identité et les identifiants
  if [ -n "$acc" ] && [ -f "$HOME/.config/git/accounts/$acc.gitconfig" ] && [ -d "$dir" ]; then
    inc="$HOME/.config/git/accounts/$acc.gitconfig"; cred="$HOME/.local/bin/dotfiles-git-credential"
  fi
  stamp="$(cockpit_src_stamp)"
  if [ -n "$stamp" ] && [ -f "$COCKPIT_UI/.source" ] && [ "$stamp" != "$(cat "$COCKPIT_UI/.source")" ]; then
    warn "L'interface n'est plus à jour avec le dépôt → dotfiles module add cockpit"
  fi
  DOTFILES_COCKPIT_REMOTE="$(data_get brain_remote)" DOTFILES_COCKPIT_PORT="$(data_get cockpit_port)" \
  DOTFILES_COCKPIT_STATE="$DOTFILES_STATE_DIR/cockpit" DOTFILES_COCKPIT_UI="$COCKPIT_UI" \
  DOTFILES_COCKPIT_GIT_INCLUDE="$inc" DOTFILES_COCKPIT_GIT_CRED_DIR="$dir" DOTFILES_COCKPIT_CRED_HELPER="$cred" \
    exec python3 "$HOME/.local/bin/dotfiles-cockpit" "$@"
}

# Réglage : port du cockpit (propre à ce Mac, non versionné)
cmd_set_cockpit() {
  local field="${1:-}" value="${2-}"
  cockpit_enabled || die "Réglages du module cockpit : dotfiles module add cockpit d'abord"
  [ $# -ge 2 ] || die "Usage : dotfiles set cockpit port <N>"
  case "$field" in
    port) case "$value" in ''|*[!0-9]*) die "port : un nombre entre 1 024 et 65 535" ;; esac
          [ "$value" -ge 1024 ] && [ "$value" -le 65535 ] || die "port : un nombre entre 1 024 et 65 535"
          data_set cockpit_port "$value" ;;
    *) die "Champ « $field » inconnu (port)" ;;
  esac
  ok "cockpit $field = $value"
}

# Remet à niveau les modules actifs (appelé par dotfiles update, utilisable seul) : ce que brain pose
# hors du dépôt (liens, hooks, plugin opencode) et l'interface du cockpit si ses sources ont changé.
modules_refresh() {
  local rc=0
  [ $# -eq 0 ] || die "Usage : dotfiles module refresh"
  brain_enabled || cockpit_enabled || { info "  Aucun module actif"; return 0; }
  if brain_enabled; then
    ( brain_run refresh ) || rc=$?
    _CASQ_LOADED=0
  fi
  if cockpit_enabled && cockpit_stale; then
    info "  Cockpit : l'interface n'est plus à jour avec le dépôt, recompilation"
    ( cockpit_prereqs && cockpit_build ) && ok "Cockpit : interface recompilée" \
      || warn "Cockpit : interface pas recompilée → dotfiles module refresh (ou dotfiles module add cockpit)"
  fi
  case $rc in
    0) ;;
    *) warn "Module brain : remise à niveau échouée (code $rc) → dotfiles brain refresh" ;;
  esac
  return 0
}

cmd_module() {
  case "${1:-list}" in
    list|ls)
      section "Modules"
      if brain_enabled; then ok "brain : actif  ${C_D}$(data_get brain_repo)$([ -z "$(data_get brain_remote)" ] && printf ' (local)')${C_Z}"
      else empty "brain : inactif  contexte, mémoire et skills partagés → dotfiles module add brain"; fi
      if cockpit_enabled; then ok "cockpit : actif  ${C_D}dotfiles cockpit${C_Z}"
      else empty "cockpit : inactif  interface de gestion du contenu partagé (demande brain) → dotfiles module add cockpit"; fi ;;
    add)
      case "${2:-}" in
        brain) shift 2; brain_add "$@" ;;
        cockpit) cockpit_add ;;
        *) die "Usage : dotfiles module add brain | cockpit" ;;
      esac ;;
    refresh) shift; modules_refresh "$@" ;;
    remove|rm)
      case "${2:-}" in
        brain) brain_remove ;;
        cockpit) cockpit_remove ;;
        *) die "Usage : dotfiles module remove brain | cockpit" ;;
      esac ;;
    *) die "Usage : dotfiles module list | add <module> | remove <module> | refresh" ;;
  esac
}

# Après une synchronisation : si connecteurs.toml ou casquettes.toml ont changé,
# regénère les configs (les connecteurs partagés passent par l'état exporté par chezmoi).
brain_acces_apply() {
  local now; now="$(brain_acces_stamp)"
  [ "$now" = "$(cat "$DOTFILES_STATE_DIR/brain-acces.stamp" 2>/dev/null)" ] && return 0
  info "  Connecteurs ou casquettes modifiés : mise à jour des configs"
  dotfiles_apply
}
cmd_brain() {
  if ! brain_enabled; then
    [ "${1:-}" = hook ] && exit 0   # hook resté après désactivation : sans effet
    die "Module brain inactif → dotfiles module add brain"
  fi
  case "${1:-status}" in
    sync) brain_run "$@" || exit $?; brain_acces_apply
          if machines_enabled && machine_commit; then brain_run sync >/dev/null 2>&1 && ok "État de ce Mac partagé (machines/$(machine_name).toml)" || warn "État de ce Mac commité, pas encore poussé : dotfiles brain sync"; fi ;;
    hook|compile|review|curate|contexte) brain_casq_run "$@" ;;
    remote) shift; cmd_brain_remote "$@" ;;
    status|init|lint|check|scaffold|merge|skills|refresh) brain_run "$@" ;;
    *) die "Usage : dotfiles brain status [--json] | contexte [--json] | sync | init | scaffold | merge [branche] | remote <adresse> | skills update|migrate|apply|clean | refresh | compile [casquette] | lint [--json] | check | review | curate" ;;
  esac
}

# Mises à jour : tout (Homebrew puis mise), ou un seul paquet Homebrew ; puis état à jour
