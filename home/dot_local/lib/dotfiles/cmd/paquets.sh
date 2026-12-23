# shellcheck shell=bash
# dotfiles : langages (mise) et catalogue d'outils.
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── Langages (mise) ──────────────────────────────────────────────────────────
# La table des langages est dans common.sh (DOTFILES_RUNTIMES) : une ligne par langage.
runtime_exists() { toml_runtimes | awk -F'\t' -v k="$1" '$1 == k { f = 1 } END { exit !f }'; }
runtime_list_names() { runtime_names | paste -sd, - | sed 's/,/, /g'; }
# Poser une question seulement si quelqu'un peut répondre (DOTFILES_ASK_NOTTY : tests)
can_ask() { [ -t 0 ] || [ -n "${DOTFILES_ASK_NOTTY:-}" ]; }

# offer_runtime LANGAGE POURQUOI : propose d'ajouter un langage nécessaire. Sans terminal, avertit seulement.
offer_runtime() {
  local rt="$1" why="$2"
  runtime_exists "$rt" && return 0
  if can_ask && ask_yn "  $why. Ajouter $rt maintenant (dotfiles runtime add $rt) ?" o; then
    cmd_runtime_add "$rt" || warn "$rt non ajouté → dotfiles runtime add $rt"
    return 0
  fi
  warn "$why → dotfiles runtime add $rt"
}

cmd_runtime_add() {
  local rt="${1:-}" no_apply=0 ver="" def prereq hint names n
  [ "${2:-}" = --no-apply ] && no_apply=1
  ensure_config
  if [ -z "$rt" ]; then
    names="$(for n in $(runtime_names); do runtime_exists "$n" || printf '%s\n' "$n"; done)"
    [ -n "$names" ] || die "Tous les langages connus sont déjà configurés (dotfiles runtime list)"
    # shellcheck disable=SC2086
    choose rt "Langage à ajouter" $names || die "Usage : dotfiles runtime add <$(runtime_names | paste -sd'|' -)>"
  fi
  runtime_known "$rt" || die "Langage inconnu : $rt ($(runtime_list_names))"
  runtime_exists "$rt" && die "$rt est déjà configuré (dotfiles runtime remove $rt pour le changer)"
  section "$rt"
  def="$(runtime_field "$rt" 2)"; prereq="$(runtime_field "$rt" 4)"; hint="$(runtime_field "$rt" 7)"
  if [ -n "$prereq" ]; then
    if [ $no_apply = 1 ]; then runtime_exists "$prereq" || warn "$rt a besoin de $prereq : pense à « dotfiles runtime add $prereq »"
    else offer_runtime "$prereq" "$rt a besoin de $prereq"; fi
  fi
  [ -z "$hint" ] || info "  $hint"
  if command -v brew >/dev/null 2>&1 && brew list --formula "$rt" >/dev/null 2>&1; then
    info "  $rt est déjà installé par Homebrew : celui de mise passera devant, Homebrew n'est pas touché."
  fi
  ask ver "$(runtime_field "$rt" 6)" "$def"
  [ -n "$def" ] && [ -z "$ver" ] && die "Version requise"
  case "$ver" in *'"'*|*'\'*|*' '*) die "Version invalide : $ver" ;; esac

  { printf '\n[data.runtimes.%s]\n' "$rt"; printf 'version = "%s"\n' "$ver"; } >> "$CHEZMOI_CONFIG"
  ok "$rt configuré (${ver:-version du projet})"
  if [ "$no_apply" != 1 ]; then
    dotfiles_apply
    if command -v mise >/dev/null 2>&1; then (cd "$HOME" && mise install) || warn "mise install a échoué"; fi
  fi
}

cmd_runtime_list() {
  local rows inst
  rows="$(toml_runtimes)"
  section "Langages" "$(printf '%s\n' "$rows" | grep -c .)"
  [ -n "$rows" ] || { empty "Aucun langage configuré. → dotfiles runtime add (python, node, uv, rust, bun…)"; return 0; }
  inst="$(command -v mise >/dev/null 2>&1 && mise ls --installed --json 2>/dev/null)"
  printf '%s' "$inst" | jq -e . >/dev/null 2>&1 || inst=""
  { printf 'LANGAGE\tVERSION PAR DÉFAUT\tINSTALLÉE\n'
  printf '%s\n' "$rows" | while IFS="$(printf '\t')" read -r rt ver; do
    local have="?"
    [ -n "$inst" ] && have="$(printf '%s' "$inst" | jq -r --arg t "$rt" '[.[$t][]? | .version // empty] | unique | join(", ")')"
    [ -n "$inst" ] && [ -z "$have" ] && have="${C_Y}absente${C_Z} → mise install"
    printf '%s\t%s\t%s\n' "$rt" "${ver:-(celle du projet)}" "$have"
  done; } | table
}

cmd_runtime_remove() {
  local rt="${1:-}"
  if [ -z "$rt" ]; then
    # shellcheck disable=SC2046
    interactive && [ -n "$(toml_runtimes)" ] && choose rt "Langage à retirer" $(toml_runtimes | cut -f1) || die "Usage : dotfiles runtime remove <langage>"
  fi
  runtime_exists "$rt" || die "Langage non configuré : ${rt:-?}"
  toml_remove_block runtimes "$rt"
  ok "$rt retiré de la config (versions déjà installées conservées : « mise prune » pour faire le ménage)"
  dotfiles_apply
}

# ── Catalogue d'outils (Homebrew, et CLI npm / pypi / cargo via mise) ───────
need_brew() { command -v brew >/dev/null 2>&1 || die "Homebrew est requis : https://brew.sh"; }
need_mise() { command -v mise >/dev/null 2>&1 || die "mise est requis (socle : dotfiles app sync)"; }
is_mise_src() { case "$1" in npm|pypi|cargo) return 0 ;; *) return 1 ;; esac; }
src_label() { case "$1" in cask) printf app ;; brew) printf formule ;; npmg) printf 'npm -g' ;; *) printf '%s' "$1" ;; esac; }
# src_flag rend --cask ou rien : on l'appelle sans guillemets pour que « rien » ne fasse aucun argument (SC2046 voulu)
src_flag()  { [ "$1" = cask ] && printf -- '--cask'; }

# in_list SOURCE NOM < lignes « source<TAB>nom »
in_list() { awk -F'\t' -v s="$1" -v n="$2" '$1 == s && $2 == n { f = 1 } END { exit !f }'; }
is_socle()    { socle_entries | in_list "$1" "$2"; }
is_declared() { toml_apps | in_list "$1" "$2"; }

# Outils CLI installés par mise (backends npm, pypi, cargo). Sortie TSV : source nom
mise_installed() {
  command -v mise >/dev/null 2>&1 || return 0
  mise ls --installed --json 2>/dev/null | jq -r 'keys[]' 2>/dev/null | awk '
    { i = index($0, ":"); if (!i) next
      s = substr($0, 1, i - 1); if (s == "pipx") s = "pypi"
      if (s == "npm" || s == "pypi" || s == "cargo") print s "\t" substr($0, i + 1) }'
}
# Paquets npm installés à la main en global (npm i -g), hors mise. Sortie TSV : npmg nom
npm_global() {
  command -v npm >/dev/null 2>&1 || return 0
  local root n s
  root="$(npm prefix -g 2>/dev/null)/lib/node_modules"; [ -d "$root" ] || return 0
  for n in "$root"/* "$root"/@*/*; do
    [ -e "$n" ] || [ -L "$n" ] || continue
    s="${n#"$root"/}"
    case "$s" in @*/*) ;; @*) continue ;; esac   # « @portée » seul : ce sont ses paquets qui comptent
    printf '%s\n' "$s"
  done | sort -u | grep -vxE 'npm|corepack' | awk '{ print "npmg\t" $0 }'
}
# Tout ce qui est installé. Sortie TSV : source nom (formules d'un tap : nom court)
installed_all() {
  brew list --formula -1 2>/dev/null | awk '{ print "brew\t" $0 }'
  brew list --cask -1 2>/dev/null | awk '{ print "cask\t" $0 }'
  mise_installed
}
# shellcheck disable=SC2046  # src_flag, voir plus haut
is_installed() {
  if is_mise_src "$1"; then mise_installed | in_list "$1" "$2"
  else brew list --versions $(src_flag "$1") "$2" >/dev/null 2>&1; fi
}
# La formule dotfiles (ADR 0020) est dotfiles lui-même, pas un outil : hors catalogue, jamais adoptée, ajoutée,
# retirée ni mise à jour par ces commandes (dotfiles update s'en charge, et la garde épinglée)
is_self_pkg() { [ "$1" = brew ] || [ -z "$1" ] || return 1; [ "${2##*/}" = dotfiles ]; }
self_pkg_refuse() { die "dotfiles s'installe et se met à jour lui-même (dotfiles update) : pas par le catalogue d'outils"; }

# Clé de comparaison : les formules d'un tap (tap/dépôt/nom) se comparent par leur nom court
KEY_AWK='function key(s, n) { if (s == "brew") sub(/.*\//, "", n); return s "\t" n }'

# Installés à la main : formules demandées, apps, CLI mise, npm -g ;
# ni dans le socle, ni au catalogue, ni ignorés. Sortie TSV : source nom
undeclared() {
  local known; known="$( { socle_entries; toml_apps; toml_ignored; tool_packages; printf 'brew\tdotfiles\n'; } | awk -F'\t' "$KEY_AWK"' { print key($1, $2) }')"
  { brew leaves --installed-on-request 2>/dev/null | awk '{ print "brew\t" $0 }'
    brew list --cask -1 2>/dev/null | awk '{ print "cask\t" $0 }'
    mise_installed; npm_global; } |
  KNOWN="$known" awk -F'\t' "$KEY_AWK"'
    BEGIN { n = split(ENVIRON["KNOWN"], k, "\n"); for (i = 1; i <= n; i++) seen[k[i]] = 1 }
    !seen[key($1, $2)]'
}

# Paquets Homebrew des outils IA configurés (dotfiles tool add les installe). Sortie TSV : source nom
tool_packages() {
  local k b
  for k in $(toml_tools | cut -f1); do
    b="$(tool_brew "$k")"
    case "$b" in --cask\ *) printf 'cask\t%s\n' "${b#--cask }" ;; *) printf 'brew\t%s\n' "$b" ;; esac
  done
}

# Nom valide selon la source (sûr dans le TOML, le Brewfile et la ligne de commande)
valid_app_for() {
  case "$1" in
    brew|cask) valid_app "$2" ;;
    npm)   printf '%s' "$2" | grep -Eq '^(@[a-z0-9][a-z0-9._-]*/)?[a-z0-9][a-z0-9._-]*$' ;;
    pypi)  printf '%s' "$2" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9._-]*$' ;;
    cargo) printf '%s' "$2" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9_-]*$' ;;
    *) return 1 ;;
  esac
}

# Arguments : --cask, --formula, --npm, --pipx|--pypi, --cargo, --no-apply ;
# ou un préfixe dans le nom (npm:prettier, pipx:black, cargo:ripgrep)
APP_SRC="" APP_NAME="" APP_NO_APPLY=0
parse_app_args() {
  APP_SRC="" APP_NAME="" APP_NO_APPLY=0 APP_YES=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --cask) APP_SRC=cask ;;
      --formula|--brew) APP_SRC=brew ;;
      --npm) APP_SRC=npm ;;
      --pipx|--pypi) APP_SRC=pypi ;;
      --cargo) APP_SRC=cargo ;;
      --no-apply) APP_NO_APPLY=1 ;;
      -y|--yes) APP_YES=1 ;;
      -*) die "Option inconnue : $1" ;;
      *) [ -z "$APP_NAME" ] || die "Un seul outil à la fois"; APP_NAME="$1" ;;
    esac
    shift
  done
  case "$APP_NAME" in
    npm:*)        APP_SRC=npm;   APP_NAME="${APP_NAME#npm:}" ;;
    pipx:*|pypi:*) APP_SRC=pypi; APP_NAME="${APP_NAME#*:}" ;;
    cargo:*)      APP_SRC=cargo; APP_NAME="${APP_NAME#cargo:}" ;;
  esac
}

# Choisit formule ou app quand l'utilisateur n'a rien précisé
guess_source() {
  local f=0 c=0 ans
  brew info --formula "$1" >/dev/null 2>&1 && f=1
  brew info --cask "$1" >/dev/null 2>&1 && c=1
  case "$f$c" in
    10) printf brew ;;
    01) printf cask ;;
    11)
      info "  « $1 » existe en formule (ligne de commande) et en app (cask)." >&2
      ask ans "Formule ou app ? (f/a)" a >&2
      case "$ans" in f|F) printf brew ;; a|A) printf cask ;; *) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}

# Ce dont a besoin chaque backend de mise (propose de l'ajouter ; sans terminal, avertit seulement)
mise_prereq_hint() {
  case "$1" in
    npm)   offer_runtime node "La plupart des CLI npm ont besoin de Node pour tourner" ;;
    pypi)  command -v uv >/dev/null 2>&1 || command -v pipx >/dev/null 2>&1 || offer_runtime uv "Les outils Python passent par uv ou pipx" ;;
    cargo) command -v cargo >/dev/null 2>&1 || offer_runtime rust "Les outils cargo se compilent avec Rust" ;;
  esac
}
mise_install_tool() { (cd "$HOME" && mise install "$1:$2") >/dev/null 2>&1; }

cmd_app_add() {
  parse_app_args "$@"
  local name="$APP_NAME" src="$APP_SRC"
  [ -n "$name" ] || die "Usage : dotfiles app add <nom> [--cask|--formula|--npm|--pipx|--cargo]"
  ! is_self_pkg "$src" "$name" || self_pkg_refuse
  ensure_config
  if [ -z "$src" ]; then
    valid_app "$name" || die "Nom invalide : $name"
    need_brew
    src="$(guess_source "$name")" || die "« $name » introuvable dans Homebrew (brew search $name). Outil npm, Python ou Rust ? → --npm, --pipx ou --cargo"
  fi
  valid_app_for "$src" "$name" || die "Nom invalide pour $(src_label "$src") : $name"
  if is_mise_src "$src"; then need_mise; else need_brew; fi
  is_socle "$src" "$name" && die "$name fait déjà partie du socle"
  is_declared "$src" "$name" && die "$name est déjà au catalogue"
  if is_installed "$src" "$name"; then
    toml_add_app "$src" "$name"
    ok "$name déjà installé : ajouté au catalogue"
  elif is_mise_src "$src"; then
    mise_prereq_hint "$src"
    toml_add_app "$src" "$name"; dotfiles_apply >/dev/null
    step "mise install $src:$name"
    if ! mise_install_tool "$src" "$name"; then
      toml_remove_app "$src" "$name"; dotfiles_apply >/dev/null
      die "Installation de $src:$name échouée : rien n'a été ajouté au catalogue"
    fi
    ok "$name installé ($src, via mise)"
    return 0
  else
    step "brew install $(src_flag "$src" | sed 's/$/ /')$name"
    # shellcheck disable=SC2046  # src_flag, voir plus haut
    brew install $(src_flag "$src") "$name" || die "Installation de $name échouée : rien n'a été ajouté au catalogue"
    toml_add_app "$src" "$name"
    ok "$name installé ($(src_label "$src"))"
  fi
  [ "$APP_NO_APPLY" = 1 ] || dotfiles_apply >/dev/null || { warn "$name est installé et au catalogue, mais la config n'est pas appliquée : règle ce qui précède, puis dotfiles update"; return 1; }
}

# Les orphelines pas encore passées en revue (liste lue sur l'entrée, déjà vues « " a b " » en argument).
# Dans une fonction : le bash 3.2 de macOS ne sait pas lire un « case » dans « $(…) ».
orphans_unseen() {
  local n
  while IFS= read -r n; do
    case "$1" in *" $n "*) ;; *) printf '%s\n' "$n" ;; esac
  done
}

# Retire les dépendances devenues inutiles, après confirmation
# review_orphans APERÇU(0/1) — passe les dépendances orphelines en revue, une par une
# (réponses lues sur le fd 3) : retirer, garder au catalogue, ignorer ou passer.
# Celles qu'un runtime de mise utilise (bibliothèque liée) sont gardées par défaut.
# Une suppression peut en libérer d'autres : elles sont proposées à leur tour.
# Résultat dans ORPH_FOUND, ORPH_REMOVED, ORPH_KEPT.
review_orphans() {
  local dry="$1" orphans used seen=" " round=0 name u ans def err
  ORPH_FOUND=0; ORPH_REMOVED=0; ORPH_KEPT=0
  while [ $round -lt 5 ]; do
    round=$((round + 1))
    orphans="$(brew_orphans | orphans_unseen "$seen")"
    [ -n "$orphans" ] || break
    used="$(orphans_used "$orphans")"
    [ $round = 1 ] && [ "$dry" = 0 ] && info "    ${C_D}[r] retirer  [g] garder (au catalogue)  [i] ignorer pour de bon  [p] passer${C_Z}"
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      seen="$seen$name "; ORPH_FOUND=$((ORPH_FOUND + 1))
      u="$(printf '%s\n' "$used" | awk -F'\t' -v n="$name" '$1 == n { print $2 }')"
      if [ "$dry" = 1 ]; then printf '    %s%s\n' "$name" "${u:+  ${C_D}(utilisée par $u : à garder)${C_Z}}"; continue; fi
      if [ -n "$u" ]; then def=g; printf '    %s %s(utilisée par %s, hors Homebrew)%s ? [r/G/i/p] ' "$name" "$C_D" "$u" "$C_Z"
      else def=r; printf '    %s ? [R/g/i/p] ' "$name"; fi
      IFS= read -r ans <&3 || ans=p
      [ -n "$ans" ] || ans="$def"
      case "$ans" in
        r|R) if err="$(brew uninstall --formula "$name" 2>&1)"; then ok "$name retiré"; ORPH_REMOVED=$((ORPH_REMOVED + 1))
             else warn "$name : $(printf '%s' "$err" | tail -1)"; fi ;;
        g|G) brew tab --installed-on-request "$name" >/dev/null 2>&1
             toml_add_app brew "$name"; ok "$name gardé (au catalogue)"; ORPH_KEPT=$((ORPH_KEPT + 1)) ;;
        i|I) brew tab --installed-on-request "$name" >/dev/null 2>&1
             toml_add_item ignored brew "$name"; ok "$name ignoré (dotfiles app unignore $name pour annuler)" ;;
        *) printf '      %spassé%s\n' "$C_D" "$C_Z" ;;
      esac
    done <<ORPH_EOF
$orphans
ORPH_EOF
    [ "$dry" = 1 ] && break
  done
}

offer_autoremove() {
  [ -n "$(brew_orphans)" ] || { ok "Aucune dépendance orpheline"; return 0; }
  info "  Dépendances qui ne servent plus à rien :"
  exec 3<&0
  review_orphans 0
}

# uninstall_any SOURCE NOM — désinstalle selon la source ; message d'erreur sur stdout
# shellcheck disable=SC2046  # src_flag, voir plus haut
uninstall_any() {
  case "$1" in
    npm|pypi|cargo) mise uninstall --all "$1:$2" 2>&1 ;;
    npmg) npm uninstall -g "$2" 2>&1 ;;
    *) brew uninstall $(src_flag "$1") "$2" 2>&1 ;;
  esac
}

cmd_app_remove() {
  parse_app_args "$@"
  local name="$APP_NAME" src="$APP_SRC" found err
  if [ -z "$name" ]; then
    # shellcheck disable=SC2046
    interactive && [ -n "$(toml_apps)" ] && choose name "Outil à retirer du catalogue" $(toml_apps | cut -f2 | sort -u) || die "Usage : dotfiles app remove <nom> [--cask|--formula|--npm|--pipx|--cargo]"
  fi
  ! is_self_pkg "$src" "$name" || self_pkg_refuse
  if [ -z "$src" ]; then
    found="$(toml_apps | awk -F'\t' -v n="$name" '$2 == n { print $1 }')"
    case "$(printf '%s\n' "$found" | grep -c .)" in
      0) src=brew ;;
      1) src="$found" ;;
      *) die "$name est au catalogue sous plusieurs formes ($(printf '%s' "$found" | tr '\n' ' ')) : précise --formula, --cask, --npm, --pipx ou --cargo" ;;
    esac
  fi
  is_socle "$src" "$name" && die "$name fait partie du socle : dotfiles en a besoin, il ne peut pas être retiré"
  is_declared "$src" "$name" || die "$name n'est pas au catalogue (dotfiles app list)"
  if is_mise_src "$src"; then need_mise; else need_brew; fi
  if is_installed "$src" "$name"; then
    if is_mise_src "$src"; then step "mise uninstall --all $src:$name"
    else step "brew uninstall $(src_flag "$src" | sed 's/$/ /')$name"; fi
    if err="$(uninstall_any "$src" "$name")"; then ok "$name désinstallé"
    else
      case "$err" in
        *"required by"*) warn "$name reste installé : d'autres outils en ont besoin ($(printf '%s' "$err" | sed -n 's/.*required by //p' | head -1))" ;;
        *) printf '%s\n' "$err" >&2; die "Désinstallation de $name échouée : il reste au catalogue" ;;
      esac
    fi
  else
    ok "$name n'était plus installé"
  fi
  toml_remove_app "$src" "$name"
  ok "$name retiré du catalogue"
  is_mise_src "$src" || offer_autoremove
  dotfiles_apply >/dev/null
}

cmd_app_list() {
  local inst u
  inst="$(installed_all)"
  if [ "${1:-}" = --json ]; then
    { socle_entries | awk '{ print $0 "\tsocle" }'; toml_apps | awk '{ print $0 "\tcatalogue" }'; } |
      INST="$inst" awk -F'\t' "$KEY_AWK"'
        BEGIN { n = split(ENVIRON["INST"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); inst[key(f[1], f[2])] = 1 } }
        { print $1 "\t" $2 "\t" $3 "\t" (inst[key($1, $2)] ? 1 : 0) }' |
      jq -Rn '[inputs | split("\t") | {name: .[1], source: (if .[0] == "cask" then "app" elif .[0] == "brew" then "formule" else .[0] end),
               origin: .[2], installed: (.[3] == "1")}]'
    return 0
  fi
  u="$(undeclared | grep -c .)"
  { socle_entries | awk '{ print $0 "\tsocle" }'; toml_apps | awk '{ print $0 "\tcatalogue" }'; } |
  INST="$inst" U="$u" B="$C_B" D="$C_D" G="$C_G" Y="$C_Y" R="$C_R" C="$C_C" Z="$C_Z" awk -F'\t' "$KEY_AWK"'
    function pl(n, s, p) { return n " " (n > 1 ? p : s) }
    function pad(s, n) { while (length(s) < n) s = s " "; return s }
    function label(s) { return s == "cask" ? "app" : s == "brew" ? "formule" : s }
    BEGIN { B = ENVIRON["B"]; D = ENVIRON["D"]; G = ENVIRON["G"]; Y = ENVIRON["Y"]; R = ENVIRON["R"]; C = ENVIRON["C"]; Z = ENVIRON["Z"]
            n = split(ENVIRON["INST"], a, "\n")
            for (i = 1; i <= n; i++) { split(a[i], f, "\t"); inst[key(f[1], f[2])] = 1 } }
    { ok = inst[key($1, $2)] ? 1 : 0
      if ($3 == "socle") { ns++; sn[ns] = $2; sok[ns] = ok; if (!ok) smiss++; if (length($2) > sw) sw = length($2) }
      else { nc++; cn[nc] = $2; ct[nc] = label($1); cok[nc] = ok; if (!ok) cmiss++; if (length($2) > cw) cw = length($2) } }
    END {
      printf "  %s%sTon catalogue%s  %s%s%s\n", B, C, Z, D, (nc ? pl(nc, "outil", "outils") : ""), Z
      if (!nc) printf "    %sVide pour l’instant → dotfiles app add <nom>, ou dotfiles app adopt%s\n", D, Z
      for (i = 1; i <= nc; i++)
        printf "    %s %s%s%s\n", (cok[i] ? G "✓" Z : R "✗" Z), pad(cn[i], cw + 3), D (cok[i] ? ct[i] : pad(ct[i], 8)) Z, (cok[i] ? "" : "  " R "absent" Z)
      if (cmiss) printf "      %s→ dotfiles app sync%s\n", D, Z
      printf "\n  %s%sSocle%s  %s%s · fourni par dotfiles, non retirable%s\n", B, C, Z, D, pl(ns, "outil", "outils"), Z
      if (!smiss) printf "    %s✓%s Tous installés\n", G, Z
      else { for (i = 1; i <= ns; i++) if (!sok[i]) printf "    %s✗%s %s%sabsent%s\n", R, Z, pad(sn[i], sw + 2), R, Z
             printf "      %s→ dotfiles app sync%s\n", D, Z }
      # Outils du socle installés : à la suite, séparés par « · », lignes de 70 caractères max
      line = ""
      for (i = 1; i <= ns; i++) if (sok[i]) {
        if (line != "" && length(line) + length(sn[i]) + 3 > 70) { printf "      %s%s%s\n", D, line, Z; line = "" }
        line = line (line == "" ? "" : " · ") sn[i]
      }
      if (line != "") printf "      %s%s%s\n", D, line, Z
      if (ENVIRON["U"] + 0 > 0)
        printf "\n  %s⚠%s %s hors catalogue  %s→ dotfiles app adopt%s\n", Y, Z, pl(ENVIRON["U"] + 0, "outil installé", "outils installés"), D, Z
    }'
}

# adopt_one SOURCE NOM — déclare un outil installé ; un paquet npm -g est migré vers mise
adopt_one() {
  if [ "$1" = npmg ]; then
    toml_add_app npm "$2"; dotfiles_apply >/dev/null
    if mise_install_tool npm "$2"; then
      npm uninstall -g "$2" >/dev/null 2>&1
      ok "$2 adopté : désormais installé par mise (npm -g retiré)"
    else
      warn "$2 : installation via mise échouée, la copie npm -g est gardée"
    fi
  else
    toml_add_app "$1" "$2"; ok "$2 adopté"
  fi
}

cmd_app_adopt() {
  parse_app_args "$@"
  ensure_config
  local name="$APP_NAME" src="$APP_SRC" rows all=0 n=0 s
  [ -z "$name" ] || ! is_self_pkg "$src" "$name" || self_pkg_refuse
  if [ -n "$name" ]; then
    if [ -z "$src" ]; then
      for s in brew cask npm pypi cargo; do is_installed "$s" "$name" && { src="$s"; break; }; done
      [ -z "$src" ] && npm_global | in_list npmg "$name" && src=npmg
      [ -n "$src" ] || die "$name n'est pas installé (dotfiles app add $name pour l'installer)"
    fi
    [ "$src" = npmg ] || valid_app_for "$src" "$name" || die "Nom invalide : $name"
    [ "$src" = npmg ] || is_installed "$src" "$name" || die "$name n'est pas installé"
    is_socle "$src" "$name" && die "$name fait déjà partie du socle"
    is_declared "${src/npmg/npm}" "$name" && die "$name est déjà au catalogue"
    adopt_one "$src" "$name"
    dotfiles_apply >/dev/null; return 0
  fi
  rows="$(undeclared)"
  [ -n "$rows" ] || { ok "Tout ce qui est installé est déclaré"; return 0; }
  info "Installés hors catalogue :"
  printf '%s\n' "$rows" | while IFS="$(printf '\t')" read -r s name; do printf '  · %s (%s)\n' "$name" "$(src_label "$s")"; done
  info "  Ce que tu n'adoptes pas reste installé ; « dotfiles app remove » ne s'applique qu'au catalogue."
  info "  Un paquet npm -g adopté passe sous mise (même outil, géré par ta config)."
  if [ "$APP_YES" = 1 ] || ask_yn "Tout adopter ?" n; then all=1; fi
  # Lecture des réponses sur le terminal (fd 3), pas sur la liste
  exec 3<&0
  while IFS="$(printf '\t')" read -r src name; do
    if [ $all = 1 ] || ask_yn "  Adopter $name ?" o <&3; then adopt_one "$src" "$name" >/dev/null; n=$((n + 1)); fi
  done <<ROWS_EOF
$rows
ROWS_EOF
  exec 3<&-
  ok "$(pl "$n" "outil ajouté" "outils ajoutés") au catalogue"
  [ $n = 0 ] || dotfiles_apply >/dev/null
}

cmd_app_sync() {
  need_brew
  [ -f "$DOTFILES_BREWFILE" ] || dotfiles_apply >/dev/null
  section "Installation du socle et du catalogue"
  step "brew bundle"
  local log; log="$(mktemp)"
  if ! brew bundle --no-upgrade --file "$DOTFILES_BREWFILE" > "$log" 2>&1; then
    tail -20 "$log" | sed 's/^/    /'; rm -f "$log"; die "brew bundle a échoué"
  fi
  local added had
  added="$(grep -E '^Installing ' "$log" | grep -v ' dependency: ' | sed 's/^Installing //' | paste -sd, - | sed 's/,/, /g')"
  had="$(grep -c '^Using ' "$log")"; rm -f "$log"
  if [ -n "$added" ]; then ok "Installé : $added"; fi
  ok "$([ "${had:-0}" -gt 0 ] && printf '%s' "$(pl "$had" "déjà présent" "déjà présents")" || echo 'Socle et catalogue à jour')"
  if toml_apps | cut -f1 | grep -qxE 'npm|pypi|cargo'; then
    step "mise install (CLI npm, Python, Rust)"
    (cd "$HOME" && mise install) >/dev/null 2>&1 || die "mise install a échoué"
  fi
  ok "Tout le catalogue est installé"
}
