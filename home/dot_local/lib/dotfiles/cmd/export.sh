# shellcheck shell=bash
# dotfiles : export, import, compare, uninstall.
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── Fichiers de Claude Code transportés par l'export ─────────────────────────
# Ta config personnelle de Claude Code (instructions, réglages, skills…) ne vit
# pas dans le dépôt : elle voyage dans l'export, en archive tar.gz encodée en base64.
CLAUDE_DIR="$HOME/.claude"
CLAUDE_FILES="CLAUDE.md settings.json keybindings.json skills commands agents hooks output-styles"
# Avec le module brain, CLAUDE.md et les skills gérées (liens) viennent du dépôt de contexte :
# elles voyagent par git, pas par l'export (ADR 0003, § 7 ; ADR 0009).
claude_present() {
  local f repo=""
  brain_enabled && repo="$(brain_repo)"
  for f in $CLAUDE_FILES; do
    [ -e "$CLAUDE_DIR/$f" ] || continue
    if [ -n "$repo" ] && [ "$f" = skills ] && [ -d "$CLAUDE_DIR/skills" ] && [ ! -L "$CLAUDE_DIR/skills" ]; then
      # dossier réel : les liens gérés par brain voyagent par git ; seules les skills non gérées partent dans l'export
      find "$CLAUDE_DIR/skills" -mindepth 1 -maxdepth 1 ! -type l ! -name '.*' | sed "s|^$CLAUDE_DIR/||" | LC_ALL=C sort
      continue
    fi
    if [ -n "$repo" ] && [ -L "$CLAUDE_DIR/$f" ]; then
      case "$(cd "$CLAUDE_DIR" && cd -P "$(dirname "$(readlink "$f")")" 2>/dev/null && pwd -P)/" in
        "$(cd "$repo" 2>/dev/null && pwd -P)"/*) continue ;;
      esac
    fi
    printf '%s\n' "$f"
  done
}
b64_decode() { base64 -d < "$1" > "$2" 2>/dev/null || base64 -D -i "$1" -o "$2"; }

# claude_export → écrit la section [claude] sur stdout (rien si aucun fichier)
claude_export() {
  local items leak tmp
  items="$(claude_present)"; [ -n "$items" ] || return 0
  # shellcheck disable=SC2086
  # shellcheck disable=SC2088  # « ~/.claude » est le texte du message, pas un chemin à développer
  leak="$(cd "$CLAUDE_DIR" && secret_scan $items)" \
    || die "~/.claude/$leak contient ce qui ressemble à un secret (jeton, clé privée, mot de passe) : export refusé. Retire-le, puis relance"
  tmp="$(mktemp)"
  # shellcheck disable=SC2086
  (cd "$CLAUDE_DIR" && tar -czf "$tmp" --exclude .DS_Store $items) || { rm -f "$tmp"; die "Archive de ~/.claude impossible"; }
  printf '\n[claude]\n# Config personnelle de Claude Code (%s) : archive tar.gz en base64\n' "$(printf '%s' "$items" | paste -sd, - | sed 's/,/, /g')"
  printf 'files = "%s"\n' "$(base64 < "$tmp" | tr -d '\n')"
  rm -f "$tmp"
}

# claude_import FICHIER — restaure les fichiers de Claude Code d'un export
claude_import() {
  local b64 dir tmp f diff="" entry
  b64="$(awk '/^[ \t]*\[/ { t = $0; gsub(/[ \t]/, "", t); in_c = (t == "[claude]"); next }
              in_c && /^[ \t]*files[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*"/, "", v); sub(/"[ \t]*$/, "", v); print v; exit }' "$1")"
  [ -n "$b64" ] || return 0
  dir="$(mktemp -d)"; tmp="$(mktemp)"
  printf '%s' "$b64" > "$tmp.b64"
  if ! b64_decode "$tmp.b64" "$tmp" || ! tar -tzf "$tmp" > "$tmp.list" 2>/dev/null; then
    rm -rf "$dir" "$tmp" "$tmp.b64" "$tmp.list"; warn "Fichiers de Claude Code illisibles dans l'export : ignorés"; return 0
  fi
  # Rien d'autre que des fichiers et des dossiers : ni lien symbolique ou physique, ni fichier spécial
  # (le premier caractère de `tar -tv` donne le type ; un lien serait recopié tel quel dans ~/.claude)
  if tar -tvzf "$tmp" 2>/dev/null | cut -c1 | grep -qv '^[-d]$'; then
    rm -rf "$dir" "$tmp" "$tmp.b64" "$tmp.list"
    die "Archive Claude Code suspecte (lien symbolique ou fichier spécial) : import refusé. N'importe que tes propres exports."
  fi
  while IFS= read -r entry; do
    case "$entry" in /*|*../*|..) rm -rf "$dir" "$tmp" "$tmp.b64" "$tmp.list"; die "Archive Claude Code suspecte ($entry) : import refusé" ;; esac
    f="${entry#./}"; f="${f%%/*}"
    case " $CLAUDE_FILES " in *" $f "*) ;; *) rm -rf "$dir" "$tmp" "$tmp.b64" "$tmp.list"; die "Archive Claude Code inattendue ($entry) : import refusé" ;; esac
  done < "$tmp.list"
  tar -xzf "$tmp" -C "$dir"
  rm -f "$tmp" "$tmp.b64" "$tmp.list"
  # Après extraction aussi, au cas où le listage n'aurait pas tout dit
  if [ -n "$(find "$dir" ! -type f ! -type d 2>/dev/null | head -1)" ]; then
    rm -rf "$dir"; die "Archive Claude Code suspecte (lien symbolique ou fichier spécial) : import refusé. N'importe que tes propres exports."
  fi
  if ! secret_scan "$dir" >/dev/null; then rm -rf "$dir"; die "Les fichiers de Claude Code de l'export contiennent ce qui ressemble à un secret : import refusé"; fi
  mkdir -p "$CLAUDE_DIR"
  for f in $(cd "$dir" && find . -type f | sed 's|^\./||'); do
    [ -e "$CLAUDE_DIR/$f" ] && ! cmp -s "$dir/$f" "$CLAUDE_DIR/$f" && diff="$diff $f"
  done
  if [ -n "$diff" ]; then
    warn "Fichiers de Claude Code déjà présents et différents :$diff"
    if [ "${IMPORT_YES:-0}" = 1 ] || ask_yn "  Les remplacer par ceux de l'export ? (les tiens sont gardés dans ~/.claude/.avant-import)" n; then
      for f in $diff; do mkdir -p "$CLAUDE_DIR/.avant-import/$(dirname "$f")"; cp -p "$CLAUDE_DIR/$f" "$CLAUDE_DIR/.avant-import/$f"; done
      cp -Rp "$dir/." "$CLAUDE_DIR/"
    else
      (cd "$dir" && find . -type f | sed 's|^\./||') | while IFS= read -r f; do
        [ -e "$CLAUDE_DIR/$f" ] || { mkdir -p "$CLAUDE_DIR/$(dirname "$f")"; cp -p "$dir/$f" "$CLAUDE_DIR/$f"; }
      done
      info "  ${C_D}Fichiers existants gardés, seuls les manquants ont été ajoutés.${C_Z}"
    fi
  else
    cp -Rp "$dir/." "$CLAUDE_DIR/"
  fi
  rm -rf "$dir"
  ok "Config de Claude Code restaurée ($(claude_present | paste -sd, - | sed 's/,/, /g'))"
}

# ── Export / réimport de la config (réinstallation) ──────────────────────────
EXPORT_LAST="$DOTFILES_STATE_DIR/dernier-export"
# shellcheck disable=SC2034  # lu par status (etat.sh)
EXPORT_REMIND_DAYS=30
# shellcheck disable=SC2120  # appelée avec ses arguments par le répartiteur de ~/.local/bin/dotfiles
cmd_export() {
  local out="" force=0 enc=0 dir plain hit
  while [ $# -gt 0 ]; do
    case "$1" in
      --force|-f) force=1 ;;
      --chiffre) enc=1 ;;
      -*) die "Option inconnue : $1" ;;
      *) [ -z "$out" ] || die "Un seul fichier"; out="$1" ;;
    esac
    shift
  done
  [ -f "$CHEZMOI_CONFIG" ] || die "Aucune config à exporter ($CHEZMOI_CONFIG)"
  [ $enc = 0 ] || command -v age >/dev/null 2>&1 || die "--chiffre : age est nécessaire (brew install age)"
  if [ -z "$out" ]; then
    # Le dossier réglé (dotfiles set export dossier …), sinon le dossier courant
    dir="$(expand_tilde "$(data_get export_dir)")"
    [ -z "$dir" ] || mkdir -p "$dir" || die "Dossier d'export impossible : $dir"
    out="${dir:+$dir/}dotfiles-$(hostname -s 2>/dev/null | tr 'A-Z ' 'a-z-' || echo mac)-$(today).toml"
    [ $enc = 0 ] || out="$out.age"
  fi
  [ -e "$out" ] && [ $force = 0 ] && die "$out existe déjà (--force pour le remplacer)"
  local data; data="$(data_section "$CHEZMOI_CONFIG")"
  [ -n "$data" ] || die "La config ne contient pas de section [data]"
  local claude; claude="$(claude_export)" || exit 1
  [ -z "$claude" ] || claude="$claude
"
  plain="$(umask 077 && mktemp)" || die "Fichier temporaire impossible"
  {
    printf '# Export dotfiles — sans aucun secret : les jetons restent dans le trousseau.\n'
    printf '# Machine : %s · %s · version %s\n' "$(hostname -s 2>/dev/null || echo ?)" "$(today)" "$(dotfiles_version)"
    printf '# Réinstaller : ./install.sh --from <ce fichier>   (Mac déjà installé : dotfiles import <ce fichier>)\n\n'
    printf '%s\n' "$data"
    printf '%s' "$claude"
  } > "$plain" || { rm -f "$plain"; die "Écriture impossible"; }
  # Mêmes motifs que le dépôt de contexte : jetons, clés privées, JWT, « mot de passe : valeur »
  if ! hit="$(secret_scan "$plain")"; then
    rm -f "$plain"
    die "La config contient ce qui ressemble à un secret (ligne ${hit##*:} de l'export) : export refusé. Range-le dans le trousseau (secret set) et retire-le de $CHEZMOI_CONFIG"
  fi
  if [ $enc = 1 ]; then
    info "  ${C_D}Choisis une phrase de passe (demandée deux fois) : sans elle, l'export est illisible${C_Z}"
    age -p -a -o "$out" "$plain" </dev/tty 2>/dev/tty || age -p -a -o "$out" "$plain" || { rm -f "$plain" "$out"; die "Chiffrement abandonné : aucun export écrit"; }
    rm -f "$plain"
  else
    mv "$plain" "$out" || { rm -f "$plain"; die "Écriture impossible : $out"; }
  fi
  chmod 600 "$out" 2>/dev/null
  mkdir -p "$DOTFILES_STATE_DIR" && printf '%s\t%s\t%s\n' "$(today)" "$(cd "$(dirname "$out")" && pwd -P | sed "s|^$HOME|~|")/$(basename "$out")" "$([ $enc = 1 ] && echo chiffré || echo clair)" > "$EXPORT_LAST"
  local na nt nr nm nc; na="$(toml_accounts | grep -c .)"; nt="$(toml_tools | grep -c .)"; nr="$(toml_apps | grep -c .)"
  nm="$(toml_mcp | grep -c .)"; nc="$(claude_present | grep -c .)"
  ok "Config exportée : $out"
  info "    ${C_D}$(pl "$na" compte comptes) · $(pl "$nt" "outil IA" "outils IA") · $(pl "$nm" "serveur MCP" "serveurs MCP") · $(pl "$nr" outil outils) au catalogue · $(pl "$nc" élément éléments) de ~/.claude · aucun jeton${C_Z}"
  if [ $enc = 1 ]; then info "    ${C_D}Chiffré (age) : garde la phrase de passe ailleurs que sur ce Mac.${C_Z}"
  else info "    ${C_D}Range ce fichier hors du Mac (NAS, clé, cloud) avant de le formater ; --chiffre pour un cloud ou un NAS partagé.${C_Z}"; fi
}

cmd_import() {
  local file="" tmp name key bin missing=0 a
  IMPORT_YES=0
  for a in "$@"; do case "$a" in -y|--yes) IMPORT_YES=1 ;; -*) die "Option inconnue : $a" ;; *) file="$a" ;; esac; done
  [ -n "$file" ] || die "Usage : dotfiles import <fichier> [--yes]"
  # Un export chiffré est déchiffré dans un fichier temporaire, retiré à la fin quoi qu'il arrive
  export_open "$file"; file="$EXPORT_PLAIN"; trap 'export_close' EXIT
  import_check "$file"
  need_brew; ensure_config
  info "  ${C_B}Réimport de la config${C_Z}  ${C_D}$file${C_Z}"

  # 1. Config : la section [data] est remplacée, le reste (sourceDir…) conservé
  if [ "$(data_section "$CHEZMOI_CONFIG")" != "$(data_section "$file")" ]; then
    if [ -n "$(toml_accounts)$(toml_tools)$(toml_apps)" ]; then
      warn "Ce Mac a déjà des comptes, outils ou un catalogue : ils seront remplacés par ceux de l'export"
      [ "${IMPORT_YES:-0}" = 1 ] || ask_yn "  Continuer ? (l'ancienne config est gardée dans chezmoi.toml.bak)" n || die "Import annulé"
    fi
    cp "$CHEZMOI_CONFIG" "$CHEZMOI_CONFIG.bak"
    tmp="$(mktemp "${CHEZMOI_CONFIG}.XXXXXX")"
    { non_data_section "$CHEZMOI_CONFIG"; printf '\n'; data_section "$file"; } > "$tmp" && mv "$tmp" "$CHEZMOI_CONFIG"
  fi
  # Fichiers de Claude Code avant l'apply : le profil dotfiles se fusionne ensuite dans settings.json
  claude_import "$file"
  if ! dotfiles_apply >/dev/null; then
    cp "$CHEZMOI_CONFIG.bak" "$CHEZMOI_CONFIG" 2>/dev/null
    die "La config importée est invalide : ancienne config restaurée"
  fi
  ok "Config en place : $(pl "$(toml_accounts | grep -c .)" compte comptes), $(pl "$(toml_tools | grep -c .)" "outil IA" "outils IA"), $(pl "$(toml_apps | grep -c .)" outil outils) au catalogue"

  # 2. Jetons : seuls ceux absents du trousseau sont demandés
  local need; need="$(for name in $(toml_accounts | cut -f1) $(toml_mcp | cut -f4 | tr ',' ' '); do kc_get "$name" >/dev/null 2>&1 || echo "$name"; done)"
  [ -n "$need" ] && info "  ${C_D}Les jetons ne sont jamais exportés : colle chacun à l'invite masquée (Entrée seule = plus tard).${C_Z}"
  for name in $need; do
    kc_get "$name" >/dev/null 2>&1 && continue
    info "  ${C_C}Jeton de $name${C_Z} ${C_D}($(account_field "$name" 2 | sed 's/^$/serveur MCP/'))${C_Z}"
    "$HOME/.local/bin/secret" set "$name" || { warn "$name sans jeton : à faire plus tard avec « secret set $name »"; missing=$((missing + 1)); }
  done

  # Clés de signature : une par Mac (la clé privée ne voyage jamais)
  local signed=0
  for name in $(toml_accounts | awk -F'\t' '$12 == "on" { print $1 }'); do
    [ -f "$(sign_key "$name")" ] && continue
    info "  ${C_C}Clé de signature de $name${C_Z} ${C_D}(nouvelle sur ce Mac)${C_Z}"
    if (sign_create "$name"); then signed=$((signed + 1)); else warn "$name : commits non signés pour l'instant → dotfiles sign on $name"; fi
  done
  [ $signed = 0 ] || dotfiles_apply >/dev/null || warn "chezmoi apply a échoué"

  # 3. Programmes des outils IA, puis catalogue et langages
  for key in $(toml_tools | cut -f1); do
    bin="$(tool_bin "$key")"
    command -v "$bin" >/dev/null 2>&1 && continue
    step "brew install $(tool_brew "$key")"
    # shellcheck disable=SC2046
    brew install $(tool_brew "$key") >/dev/null 2>&1 && ok "$(tool_label "$key") installé" || warn "$(tool_label "$key") : installation échouée"
  done
  cmd_app_sync || warn "Catalogue incomplet : relance « dotfiles app sync »"
  [ -z "$(prefs_declared)" ] || cmd_pref sync || warn "Réglages macOS incomplets : relance « dotfiles pref sync »"
  if [ -n "$(toml_runtimes)" ] && command -v mise >/dev/null 2>&1; then
    (cd "$HOME" && mise install) >/dev/null 2>&1 && ok "Langages installés (mise)" || warn "mise install a échoué : relance-le plus tard"
  fi
  if menubar_enabled; then cmd_menubar on >/dev/null 2>&1 && ok "Barre des menus réactivée" || warn "Barre des menus : dotfiles menubar on"; fi
  if brain_enabled; then (brain_add </dev/null) >/dev/null 2>&1 && ok "Module brain réactivé ($(data_get brain_repo))" || warn "Module brain : dépôt de contexte non cloné → dotfiles module add brain"; fi
  status_compute >/dev/null 2>&1 || true
  if [ $missing = 0 ]; then printf '\n  %s%s✓ Mac réinstallé%s  %s→ dotfiles doctor pour tout vérifier%s\n' "$C_G" "$C_B" "$C_Z" "$C_D" "$C_Z"
  else printf '\n  %s⚠ Réinstallé, %s à saisir%s  %s→%s %ssecret set <nom>, puis dotfiles doctor%s\n' "$C_Y" "$(pl "$missing" jeton jetons)" "$C_Z" "$C_D" "$C_Z" "$C_B" "$C_Z"; fi
}

# ── Plusieurs Macs (ADR 0014) : comparer à un export ou à un autre Mac ──────
# État comparable d'une config ($CHEZMOI_CONFIG) : TSV genre<TAB>clé<TAB>valeur. --comptes : avec les
# noms de comptes (jamais dans machines/ du dépôt de contexte : seulement pour comparer sur ce Mac).
config_state() {
  toml_apps | awk -F'\t' '{ print "catalogue\t" $1 "/" $2 "\t" }'
  toml_runtimes | awk -F'\t' '{ print "langages\t" $1 "\t" $2 }'
  toml_mcp | awk -F'\t' '{ print "mcp\t" $1 "\t" }'
  toml_tools | awk -F'\t' '{ print "outils_ia\t" $1 "\t" }'
  # Valeur normalisée (oui → true…) : un export écrit à la main ou ancien se compare sans faux écart
  local pn pv
  while IFS="$(printf '\t')" read -r pn pv; do
    [ -n "$pn" ] || continue; printf 'reglages\t%s\t%s\n' "$pn" "$(pref_norm "$pn" "$pv" 2>/dev/null || printf '%s' "$pv")"
  done <<PREFS_EOF
$(prefs_declared)
PREFS_EOF
  [ "${1:-}" != --comptes ] || toml_accounts | awk -F'\t' '{ print "comptes\t" $1 "\t" $2 }'
}
# Fichier machines/<mac>.toml → même TSV ; et l'inverse
machine_file_state() {
  awk '/^\[/ { k = $0; gsub(/[][ \t]/, "", k); next }
       k != "" && /=/ { n = $0; sub(/[ \t]*=.*/, "", n); gsub(/^"|"$/, "", n)
                        v = $0; sub(/^[^=]*=[ \t]*/, "", v); gsub(/^"|"[ \t]*$/, "", v); print k "\t" n "\t" v }' "$1"
}
machine_toml() { # machine_toml NOM < TSV
  printf '# État du Mac « %s » (%s), écrit par dotfiles brain sync (ADR 0014)\n' "$1" "$(today)"
  printf '# Catalogue, langages, noms des serveurs MCP, outils IA, réglages : jamais de compte ni de jeton.\n'
  sort | awk -F'\t' '$1 != p { printf "\n[%s]\n", $1; p = $1 } { printf "\"%s\" = \"%s\"\n", $2, $3 }'
}
machine_name() { (scutil --get LocalHostName 2>/dev/null || hostname -s 2>/dev/null || echo mac) | tr 'A-Z ' 'a-z-' | tr -cd 'a-z0-9-'; }
machines_enabled() { [ "$(data_get brain_machines)" = true ] && [ -n "$(brain_dir)" ]; }
# Les autres Macs du dépôt de contexte : NOM<TAB>FICHIER
machines_others() {
  local d f me; d="$(brain_dir)/machines"; me="$(machine_name)"
  [ -d "$d" ] || return 0
  for f in "$d"/*.toml; do [ -f "$f" ] || continue; [ "$(basename "$f" .toml)" = "$me" ] || printf '%s\t%s\n' "$(basename "$f" .toml)" "$f"; done
}
# Écrit machines/<ce Mac>.toml et le commite s'il a changé (0 = un commit à pousser)
machine_commit() {
  local repo f tmp hit; repo="$(brain_dir)"; [ -n "$repo" ] || return 1
  f="$repo/machines/$(machine_name).toml"; mkdir -p "$repo/machines"
  tmp="$(mktemp)"; config_state | machine_toml "$(machine_name)" > "$tmp"
  if ! hit="$(secret_scan "$tmp")"; then rm -f "$tmp"; warn "machines/ : l'état de ce Mac contient ce qui ressemble à un secret (ligne ${hit##*:}) : non écrit"; return 1; fi
  # Seul l'en-tête (la date) a changé : rien à écrire
  if [ -f "$f" ] && [ "$(grep -v '^#' "$f")" = "$(grep -v '^#' "$tmp")" ]; then rm -f "$tmp"; return 1; fi
  mv "$tmp" "$f"
  git -C "$repo" add "machines/$(machine_name).toml" && git -C "$repo" commit -q -m "machines/$(machine_name) : état du $(today)" -- "machines/$(machine_name).toml" >/dev/null 2>&1
}
# state_diff A B → TSV signe<TAB>genre<TAB>clé<TAB>valeur ici<TAB>valeur là-bas (+ seulement ici, − seulement là-bas, ≠)
state_diff() {
  # FILENAME et pas NR == FNR : un premier fichier vide (Mac neuf) ferait lire le second comme le premier
  awk -F'\t' 'FILENAME == ARGV[1] { a[$1 "\t" $2] = $3; next } { b[$1 "\t" $2] = $3 }
    END { for (k in a) if (!(k in b)) print "+\t" k "\t" a[k] "\t"; else if (a[k] != b[k]) print "≠\t" k "\t" a[k] "\t" b[k]
          for (k in b) if (!(k in a)) print "−\t" k "\t\t" b[k] }' "$1" "$2" | sort -t"$(printf '\t')" -k2,2 -k3,3
}
compare_label() { case "$1" in catalogue) echo "Catalogue" ;; langages) echo "Langages" ;; mcp) echo "Serveurs MCP" ;; outils_ia) echo "Outils IA" ;; reglages) echo "Réglages macOS" ;; comptes) echo "Comptes" ;; *) echo "$1" ;; esac; }
cmd_compare() {
  local what="" align=0 a here there d other label n
  for a in "$@"; do case "$a" in --aligner) align=1 ;; -*) die "Usage : dotfiles compare <export|mac> [--aligner]" ;; *) what="$a" ;; esac; done
  [ -n "$what" ] || die "Usage : dotfiles compare <export|mac> [--aligner]"
  here="$(mktemp)"; there="$(mktemp)"; d="$(mktemp)"
  if [ -f "$what" ]; then
    export_open "$what"; trap 'export_close; rm -f "$here" "$there" "$d"' EXIT
    import_check "$EXPORT_PLAIN"
    config_state --comptes > "$here"; ( CHEZMOI_CONFIG="$EXPORT_PLAIN"; config_state --comptes ) > "$there"; label="l'export"
  else
    other="$(machines_others | awk -F'\t' -v n="$what" '$1 == n { print $2 }')"
    [ -n "$other" ] || die "Ni fichier ni Mac connu : $what$(machines_enabled && printf ' (Macs suivis : %s)' "$(machines_others | cut -f1 | paste -sd' ' -)")"
    trap 'rm -f "$here" "$there" "$d"' EXIT
    config_state > "$here"; machine_file_state "$other" > "$there"; label="$what"
  fi
  state_diff "$here" "$there" > "$d"
  printf '  %s%sCe Mac et %s%s\n' "$C_B" "$C_C" "$label" "$C_Z"
  if [ ! -s "$d" ]; then info ""; ok "Aucune différence"; return 0; fi
  for g in catalogue langages mcp outils_ia reglages comptes; do
    n="$(awk -F'\t' -v g="$g" '$2 == g' "$d" | grep -c .)"; [ "$n" -gt 0 ] || continue
    section "$(compare_label "$g")" "$n"
    awk -F'\t' -v g="$g" -v G="$C_G" -v R="$C_R" -v Y="$C_Y" -v D="$C_D" -v Z="$C_Z" '$2 == g {
      if ($1 == "+") printf "    %s+%s %s  %sseulement ici%s\n", G, Z, $3 ($4 != "" ? " = " $4 : ""), D, Z
      else if ($1 == "−") printf "    %s−%s %s  %sseulement là-bas%s\n", R, Z, $3 ($5 != "" ? " = " $5 : ""), D, Z
      else printf "    %s≠%s %s  %sici %s, là-bas %s%s\n", Y, Z, $3, D, $4, $5, Z }' "$d"
  done
  info ""
  if [ $align = 0 ]; then
    grep -q '^−' "$d" && info "  ${C_D}Ajouter ici ce qui n'est que là-bas : dotfiles compare $what --aligner${C_Z}"
    return 0
  fi
  # Aligner : une question par élément qui n'est que là-bas (ou dont la valeur diffère, pour les réglages)
  local sign g key val cmd ans
  # Séparateur \037 : la tabulation est un blanc pour read, deux de suite (valeur vide) n'en feraient qu'une
  while IFS="$(printf '\037')" read -r sign g key _ val; do
    case "$sign:$g" in
      "−:catalogue") case "${key%%/*}" in cask) cmd="app add ${key#*/} --cask" ;; brew) cmd="app add ${key#*/} --formula" ;;
                       npm) cmd="app add ${key#*/} --npm" ;; pypi|pipx) cmd="app add ${key#*/} --pipx" ;; cargo) cmd="app add ${key#*/} --cargo" ;; *) cmd="" ;; esac ;;
      "−:langages") cmd="runtime add $key" ;;
      "−:reglages"|"≠:reglages") cmd="pref add $key $val" ;;
      "−:"*) info "  ${C_D}$(compare_label "$g") : $key, à ajouter à la main si tu le veux${C_Z}"; continue ;;
      *) continue ;;
    esac
    [ -n "$cmd" ] || continue
    printf '  dotfiles %s ? [o/N] ' "$cmd"; IFS= read -r ans <&3 || ans=n
    case "$ans" in o|O|y|Y) "$0" $cmd </dev/null >/dev/null 2>&1 && ok "$cmd" || warn "$cmd : échec (relance-le à la main)" ;; *) printf '      %spassé%s\n' "$C_D" "$C_Z" ;; esac
  done 3<&0 <<ROWS_EOF
$(grep -E '^(−|≠)' "$d" | tr '\t' '\037')
ROWS_EOF
}

# ── Désinstaller (#199) ──────────────────────────────────────────────────────
# L'inverse d'install.sh, étape par étape, avec accord. Ne retire que ce que dotfiles a
# posé : dans les fichiers partagés (réglages des agents, Docker), seulement les valeurs
# notées comme posées par dotfiles et inchangées depuis (*.dotfiles-applied, *-mcp.json).
# Les jetons et les clés de signature restent, sauf --avec-jetons.
# json_unmerge FICHIER : retire de FICHIER ce que json_merge y a posé (FICHIER.dotfiles-applied)
json_unmerge() {
  local f="$1" a="$1.dotfiles-applied" tmp
  [ -f "$f" ] && [ -f "$a" ] && jq -e . "$f" >/dev/null 2>&1 && jq -e . "$a" >/dev/null 2>&1 || { rm -f "$a"; return 0; }
  tmp="$(mktemp "$f.XXXXXX")" || return 1
  if jq --slurpfile a "$a" '
      def leaves: [paths(type != "object") | select(all(.[]; type == "string"))];
      def drop($p): delpaths([$p]) | if ($p | length) > 1 and getpath($p[:-1]) == {} then drop($p[:-1]) else . end;
      ($a[0]) as $old
      | reduce ($old | leaves)[] as $p (.; if getpath($p) == ($old | getpath($p)) then drop($p) else . end)
      | if (.permissions | type) == "object" and (.permissions.deny | type) == "array" then
          .permissions.deny -= ($old.permissions.deny // []) | if .permissions.deny == [] then del(.permissions.deny) else . end
          | if .permissions == {} then del(.permissions) else . end
        elif (.permissions | type) == "array" then
          .permissions -= (if ($old.permissions | type) == "array" then $old.permissions else [] end)
          | if .permissions == [] then del(.permissions) else . end
        else . end
      | if (.experimental.policies? | type) == "array" then
          .experimental.policies -= ($old.experimental.policies? // [])
          | if .experimental.policies == [] then del(.experimental.policies) else . end
          | if .experimental == {} then del(.experimental) else . end
        else . end' "$f" > "$tmp"; then
    mv "$tmp" "$f"; rm -f "$a"
  else rm -f "$tmp"; warn "$f : réglages de dotfiles non retirés (fichier laissé tel quel)"; return 1; fi
}
# mcp_unapply FICHIER CHEMIN_JSON NOTE : retire les serveurs MCP posés par dotfiles et inchangés
mcp_unapply() {
  local f="$1" p="$2" mine="$3" tmp
  [ -f "$f" ] && [ -f "$mine" ] && jq -e . "$f" >/dev/null 2>&1 || return 0
  tmp="$(mktemp "$f.XXXXXX")" || return 1
  if jq --slurpfile had "$mine" --argjson p "$p" '
      ($had[0]) as $h
      | (getpath($p) // {} | with_entries(select(.key as $k | $h[$k] == null or .value != $h[$k]))) as $m
      | if $m == {} then delpaths([$p]) | (if ($p | length) > 1 and getpath($p[:-1]) == {} then delpaths([$p[:-1]]) else . end)
        else setpath($p; $m) end' "$f" > "$tmp"; then chmod 600 "$tmp"; mv "$tmp" "$f"
  else rm -f "$tmp"; fi
}
# Dernière copie d'origine d'un fichier, faite par install.sh dans ~/.dotfiles-backup/<date>/
uninstall_backup_of() {
  local rel="${1#"$HOME"/}" d last=""
  for d in "$HOME"/.dotfiles-backup/*/; do [ -f "$d$rel" ] && last="$d$rel"; done
  [ -n "$last" ] && printf '%s' "$last"
}
cmd_uninstall() {
  local with_tokens=0 a f b n=0 restored=0 oc="$HOME/.config/opencode/opencode.json" mine dk="$HOME/.docker/config.json" tmp
  for a in "$@"; do case "$a" in --avec-jetons) with_tokens=1 ;; *) die "Usage : dotfiles uninstall [--avec-jetons]" ;; esac; done
  section "Désinstaller dotfiles"
  info "  Retire ce que dotfiles a posé sur ce Mac, étape par étape. Restent : Homebrew et tes apps, tes dépôts,"
  info "  ta config (chezmoi.toml, pour réinstaller), et tes jetons au trousseau$([ $with_tokens = 1 ] && printf ' (sauf : --avec-jetons)')."
  ask_yn "Désinstaller dotfiles de ce Mac ?" n || { info "  Annulé."; return 0; }
  if [ -f "$CHEZMOI_CONFIG" ] && ask_yn "Exporter d'abord ta config (sans aucun jeton), pour réinstaller plus tard ?" o; then
    ( cd "$HOME" && cmd_export ) || warn "Export impossible : continue sans, ou arrête (Ctrl-C) et lance dotfiles export"
  fi

  step "Modules"
  cockpit_enabled && cockpit_remove
  brain_enabled && brain_remove
  [ -f "$MENUBAR_PLIST" ] && cmd_menubar off

  step "Agents IA (seulement ce que dotfiles a posé)"
  json_unmerge "$HOME/.claude/settings.json" && ok "Claude Code : réglages de dotfiles retirés, les tiens gardés"
  json_unmerge "$oc" && [ -f "$oc" ] && ok "opencode : réglages de dotfiles retirés, les tiens gardés"
  mcp_unapply "$HOME/.claude.json" '["mcpServers"]' "$DOTFILES_CONFIG_DIR/claude-mcp.json"
  mcp_unapply "$oc" '["mcp","servers"]' "$DOTFILES_CONFIG_DIR/opencode-mcp.json"
  mine="$DOTFILES_CONFIG_DIR/opencode-mcp-dirs.json"
  if [ -f "$mine" ]; then
    for a in $(jq -r 'keys[]' "$mine" 2>/dev/null); do
      f="$a/opencode.json"
      [ -f "$f" ] && [ "$(jq -cS . "$f" 2>/dev/null)" = "$(jq -cS --arg d "$a" '.[$d]' "$mine")" ] && rm -f "$f"
    done
  fi
  ok "Serveurs MCP de dotfiles retirés (ceux ajoutés autrement sont gardés)"

  step "Docker et git"
  if [ -f "$dk" ] && jq -e '.credHelpers' "$dk" >/dev/null 2>&1; then
    tmp="$(mktemp "$dk.XXXXXX")"
    jq '.credHelpers |= with_entries(select(.value != "dotfiles")) | if .credHelpers == {} then del(.credHelpers) else . end' "$dk" > "$tmp" \
      && mv "$tmp" "$dk" && ok "Docker : plus d'assistant d'identifiants dotfiles" || rm -f "$tmp"
  fi
  rm -rf "$HOME/.config/git/accounts" "$HOME/.config/git/accounts.gitconfig" "$HOME/.config/git/allowed_signers" \
    "$HOME/.config/zsh/generated" "$HOME/.config/mise/conf.d/dotfiles.toml"

  step "Fichiers de dotfiles (~/.zshrc, ~/.gitconfig, commandes…)"
  while IFS= read -r f; do
    case "$f" in "$HOME"/*) ;; *) continue ;; esac
    [ -f "$f" ] || [ -L "$f" ] || continue
    rm -f "$f"; n=$((n + 1))
    if b="$(uninstall_backup_of "$f")"; then cp -p "$b" "$f" && restored=$((restored + 1))
    else   # dossiers devenus vides (~/.config/zsh/completions…), jusqu'au dossier personnel exclu
      a="$(dirname "$f")"; while [ "$a" != "$HOME" ] && rmdir "$a" 2>/dev/null; do a="$(dirname "$a")"; done
    fi
  done <<EOF_MANAGED
$(chezmoi managed --include=files --path-style=absolute 2>/dev/null)
EOF_MANAGED
  ok "$(pl "$n" fichier fichiers) retiré$([ "$n" -gt 1 ] && printf s), $(pl "$restored" "version d'origine remise" "versions d'origine remises") (copies d'install.sh)"
  [ -n "$HOME" ] && rm -rf "$HOME/.local/lib/dotfiles"   # caches Python compris
  [ -n "$DOTFILES_CONFIG_DIR" ] && rm -rf "$DOTFILES_CONFIG_DIR"
  [ -n "$DOTFILES_STATE_DIR" ] && rm -rf "$DOTFILES_STATE_DIR"

  step "Jetons et clés de signature"
  local kcs keys k
  kcs="$(casquette_keychains --avec-principal | tr '\n' ' ')"
  keys=""; for k in "$HOME/.ssh"/dotfiles-sign-*; do [ -e "$k" ] && keys="$keys${k##*/} "; done
  if [ $with_tokens = 1 ] && [ -n "$kcs$keys" ]; then
    local confirm
    printf '  Tape « supprimer » pour effacer définitivement les trousseaux (%s) et les clés de signature : ' "${kcs:-aucun}"
    IFS= read -r confirm || confirm=""
    if [ "$confirm" = supprimer ]; then
      for a in $kcs; do "$SECURITY_BIN" delete-keychain "$a" >/dev/null 2>&1 && ok "Trousseau ${a%.keychain-db} supprimé"; done
      for a in $keys; do rm -f "$HOME/.ssh/$a"; done
      [ -z "$keys" ] || ok "Clés de signature supprimées (retire-les aussi chez l'hébergeur)"
    else info "  Confirmation incorrecte : jetons et clés gardés."; with_tokens=0; fi
  fi

  section "Ce qui reste"
  info "  · Homebrew, tes outils et tes apps (brew list)"
  info "  · tes dépôts dans $(workspace_root), et le dépôt de dotfiles lui-même ($(repo_dir))"
  local brain_repo_dir; brain_repo_dir="$(awk -F'"' '/^[ \t]*brain_repo[ \t]*=/ { print $2; exit }' "$CHEZMOI_CONFIG" 2>/dev/null)"
  [ -z "$brain_repo_dir" ] || info "  · ton dépôt de contexte ($brain_repo_dir)"
  info "  · ta config, pour réinstaller : $CHEZMOI_CONFIG (avec l'export, s'il a été fait)"
  [ ! -d "$HOME/.dotfiles-backup" ] || info "  · les copies faites à l'installation : ~/.dotfiles-backup"
  if [ $with_tokens = 0 ] && [ -n "$kcs$keys" ]; then
    info "  · tes jetons : trousseaux ${kcs% } (Trousseaux d'accès), et ${keys:+les clés }${keys:+$keys}"
    info "    ${C_D}pour les effacer : dotfiles uninstall --avec-jetons, ou security delete-keychain <trousseau>${C_Z}"
  fi
  info "  · Claude Code et opencode gardent tes réglages ; leurs sauvegardes d'origine : *.dotfiles-bak"
  info "  ${C_D}Ouvre un nouveau terminal. Réinstaller : ./install.sh (ou ./install.sh --from <export>)${C_Z}"
}
