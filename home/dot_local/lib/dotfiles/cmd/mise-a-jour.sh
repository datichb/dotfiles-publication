# shellcheck shell=bash
# dotfiles : dotfiles update et ses clés de confiance.
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── Mettre à jour dotfiles lui-même ──────────────────────────────────────────
# git pull (avance rapide seulement), aperçu de chezmoi diff, puis chezmoi apply.
# Modules actifs remis à niveau par la version de dotfiles qui vient d'être appliquée (pas par celle qui tourne :
# elle peut être l'ancienne), sans jamais faire échouer la mise à jour
update_modules() {
  # Ancien jeton d'agent (un second compte) → jeton des agents de son compte (ADR 0016)
  if grep -q '^[[:space:]]*agent_account[[:space:]]*=' "$CHEZMOI_CONFIG" 2>/dev/null; then
    "$HOME/.local/bin/dotfiles" account agent --migrer || warn "Conversion du jeton des agents incomplète → dotfiles doctor"
  fi
  brain_enabled || cockpit_enabled || return 0
  "$HOME/.local/bin/dotfiles" module refresh || warn "Remise à niveau des modules incomplète → dotfiles module refresh"
}

# Retour arrière (#197) : le commit d'avant la dernière avance du dépôt, et la version
# écartée par « update --revenir » (mises à jour suspendues jusqu'au prochain update).
UPDATE_PREV="$DOTFILES_STATE_DIR/update-prev"
UPDATE_SUSPENDED="$DOTFILES_STATE_DIR/update-suspendu"

update_revert() { # update_revert YES
  local yes="$1" src prev cur
  src="$(repo_dir)"
  [ -n "$src" ] && git -C "$src" rev-parse --git-dir >/dev/null 2>&1 || die "Dépôt dotfiles introuvable"
  [ "$(git -C "$src" symbolic-ref --quiet --short HEAD 2>/dev/null)" = "$DOTFILES_BRANCH" ] || die "Le dépôt n'est pas sur $DOTFILES_BRANCH : retour impossible"
  [ -z "$(git -C "$src" status --porcelain --untracked-files=no)" ] || die "Modifications locales dans $src : commite-les ou mets-les de côté avant de revenir en arrière"
  prev="$(cat "$UPDATE_PREV" 2>/dev/null)"
  [ -n "$prev" ] || die "Aucune version précédente notée (elle l'est à chaque dotfiles update qui avance le dépôt)"
  cur="$(git -C "$src" rev-parse HEAD)"
  [ "$prev" != "$cur" ] || die "Le dépôt est déjà sur la version précédente ($(git -C "$src" rev-parse --short "$prev"))"
  # La version précédente était installée, donc déjà vérifiée : elle doit être une ancêtre de l'actuelle
  git -C "$src" merge-base --is-ancestor "$prev" "$cur" 2>/dev/null \
    || die "La version notée ($(printf '%.7s' "$prev")) n'est pas une version antérieure de ce dépôt : retour impossible, à faire à la main"
  printf '  %s%sRetour à la version précédente%s  %s%s → %s%s\n\n' "$C_B" "$C_C" "$C_Z" "$C_D" "$(git -C "$src" rev-parse --short "$cur")" "$(git -C "$src" rev-parse --short "$prev")" "$C_Z"
  local news; news="$(news_between "$prev" "$cur")"
  if [ -n "$news" ]; then info "  Ce que tu perds en revenant :"; printf '%s\n' "$news" | news_print
  else info "  Changements retirés :"; git -C "$src" log --format="    ${C_D}%h${C_Z}  %s" "$prev..$cur" | head -20; fi
  info ""
  if [ "$yes" = 0 ] && ! ask_yn "  Revenir à $(git -C "$src" rev-parse --short "$prev") et l'appliquer ?" o; then
    info "  Rien n'est changé."; return 0
  fi
  git -C "$src" reset --quiet --keep "$prev" || die "Retour du dépôt impossible (git reset --keep)"
  dotfiles_apply || die "chezmoi apply a échoué sur la version précédente : chezmoi diff pour voir, puis chezmoi apply"
  mkdir -p "$DOTFILES_STATE_DIR"; printf '%s\n' "$cur" > "$UPDATE_SUSPENDED"; rm -f "$UPDATE_PREV"
  ok "dotfiles $(repo_version) réappliqué (version précédente)"
  shell_reload_mark
  info "  ${C_D}Mises à jour suspendues : la version écartée sera reproposée au prochain dotfiles update.${C_Z}"
  status_compute >/dev/null 2>&1 || true; menubar_ping
}

# Après une mise à jour appliquée, le shell doit relire sa config. Lancé depuis la fonction dotfiles de
# zsh (functions.zsh, DOTFILES_SHELL_RELOAD=1) : on lui laisse un drapeau, elle fait exec zsh une fois la
# commande finie (un programme ne peut pas remplacer le shell qui l'a lancé). Sinon : le conseil.
shell_reload_mark() {
  if [ -n "${DOTFILES_SHELL_RELOAD:-}" ]; then mkdir -p "$DOTFILES_STATE_DIR" && : > "$DOTFILES_STATE_DIR/shell-reload"
  else info "  ${C_D}Rouvre le Terminal (ou exec zsh) pour charger la nouvelle config.${C_Z}"; fi
}

cmd_update() {
  local yes=0 noverify=0 revert=0 tobrew=0 src branch dirty behind ahead prev="" oldprev=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -y|--yes) yes=1 ;;
      --no-verify) noverify=1 ;;
      --revenir) revert=1 ;;
      --vers-homebrew) tobrew=1 ;;
      *) die "Option inconnue : $1" ;;
    esac
    shift
  done
  ensure_config
  [ $tobrew = 0 ] || { update_to_brew "$yes"; return; }
  if repo_brew; then
    if [ $revert = 1 ]; then update_revert_brew "$yes"; else update_brew "$yes"; fi; return
  fi
  [ $revert = 0 ] || { update_revert "$yes"; return; }
  src="$(repo_dir)"
  [ -n "$src" ] && git -C "$src" rev-parse --git-dir >/dev/null 2>&1 || die "Dépôt dotfiles introuvable (sourceDir de $CHEZMOI_CONFIG : ${src:-absent})"
  branch="$(git -C "$src" symbolic-ref --quiet --short HEAD 2>/dev/null)"
  [ "$branch" = "$DOTFILES_BRANCH" ] || die "Le dépôt est sur « ${branch:-un commit détaché} », pas sur $DOTFILES_BRANCH : repasse dessus (git -C $src switch $DOTFILES_BRANCH), ou mets à jour à la main"
  dirty="$(git -C "$src" status --porcelain --untracked-files=no)"
  if [ -n "$dirty" ]; then
    warn "Modifications locales dans $src :"
    printf '%s\n' "$dirty" | sed 's/^/      /' >&2
    die "Mise à jour annulée : commite-les ou mets-les de côté (git -C $src stash), puis relance"
  fi
  printf '  %s%sMise à jour de dotfiles%s  %s%s%s\n\n' "$C_B" "$C_C" "$C_Z" "$C_D" "$src" "$C_Z"
  step "git fetch"
  repo_fetch || die "Dépôt distant injoignable (réseau, ou trousseau verrouillé → secret unlock)"
  # shellcheck disable=SC2034  # lu par repo_fetch (~/.local/bin/dotfiles)
  DOTFILES_FETCHED=1
  behind="$(repo_behind)"; ahead="$(git -C "$src" rev-list --count "origin/$DOTFILES_BRANCH..HEAD" 2>/dev/null)"
  if [ "${ahead:-0}" -gt 0 ] && [ "${behind:-0}" -gt 0 ]; then
    die "Ton dépôt local et le dépôt distant ont divergé ($(pl "$ahead" "commit local" "commits locaux"), $(pl "$behind" distant distants)) : règle-le à la main (git -C $src pull --rebase)"
  fi
  if [ "${behind:-0}" -gt 0 ]; then
    info "  ${C_B}$(pl "$behind" nouveauté nouveautés)${C_Z}"
    # Ces commits vont exécuter du code sur ce Mac : ils doivent être signés par une clé de confiance
    if [ $noverify = 1 ]; then
      warn "  --no-verify : signatures NON vérifiées. N'utilise ceci que si tu as relu les commits (git -C $src log -p HEAD..origin/$DOTFILES_BRANCH)"
    else
      [ -d "$(trust_dir)" ] || { info "  ${C_D}Première vérification : je fige les clés de confiance de ce Mac (dotfiles trust)${C_Z}"; trust_init || die "Clés de confiance non figées"; }
      ( cd "$src" && trust_check HEAD "origin/$DOTFILES_BRANCH" ) \
        || die "Mise à jour refusée : des commits ne sont pas signés par une clé de confiance. Rien n'a été modifié. Vérifie qui les a poussés ; clés de confiance : dotfiles trust"
      ok "Commits signés par une clé de confiance"
    fi
    local news; news="$(news_between HEAD "origin/$DOTFILES_BRANCH")"
    if [ -n "$news" ]; then
      info ""; info "  ${C_B}Ce qui change pour toi${C_Z}"; printf '%s\n' "$news" | news_print
      info "  ${C_D}Le détail des $(pl "$behind" commit commits) : git -C $src log HEAD..origin/$DOTFILES_BRANCH${C_Z}"; info ""
    else
      git -C "$src" log --format="    ${C_D}%h${C_Z}  %s" "HEAD..origin/$DOTFILES_BRANCH" | head -20
    fi
    prev="$(git -C "$src" rev-parse HEAD)"; oldprev="$(cat "$UPDATE_PREV" 2>/dev/null)"
    git -C "$src" merge --ff-only --quiet "origin/$DOTFILES_BRANCH" || die "Avance rapide impossible : mets à jour à la main"
    mkdir -p "$DOTFILES_STATE_DIR"; printf '%s\n' "$prev" > "$UPDATE_PREV"
    ok "Dépôt à jour ($(repo_version))"
  elif [ "$(dotfiles_version)" = "$(repo_version)" ]; then
    rm -f "$UPDATE_SUSPENDED"
    ok "Déjà à jour ($(repo_version))"; status_mark_dotfiles_current; update_modules "$yes"; menubar_ping; return 0
  else
    ok "Dépôt à jour ($(repo_version)), pas encore appliqué sur ce Mac"
  fi

  update_preview_apply "$yes" update_refused_repo "$prev" "$oldprev" "$src"
}

# Refus de l'aperçu, mode dépôt : le dépôt revient où il était. Sinon la prochaine commande qui applique
# (account add, regen…) installerait cette mise à jour sans l'avoir montrée.
update_refused_repo() { # update_refused_repo PREV OLDPREV SRC
  if [ -n "$1" ] && git -C "$3" reset --quiet --keep "$1"; then
    if [ -n "$2" ]; then printf '%s\n' "$2" > "$UPDATE_PREV"; else rm -f "$UPDATE_PREV"; fi
    info "  Rien n'est appliqué, le dépôt revient à $(repo_version). Plus tard : dotfiles update"
  else
    info "  Rien n'est appliqué. Plus tard : dotfiles update"
  fi
}

# update_preview_apply YES SI_REFUS [ARGS…] — aperçu (chezmoi diff), question, application. Commun aux deux modes ;
# SI_REFUS est appelée avec ARGS quand l'aperçu est refusé.
update_preview_apply() {
  local yes="$1" refus="$2"; shift 2
  local diff; diff="$(${DOTFILES_DIFF_CMD:-chezmoi diff --no-pager --color=false} 2>/dev/null)"
  if [ -n "$diff" ]; then
    section "Ce qui va changer sur ton Mac" "(chezmoi diff)"; info ""
    printf '%s\n' "$diff" | head -200 | awk -v g="$C_G" -v r="$C_R" -v c="$C_C" -v d="$C_D" -v z="$C_Z" '
      { gsub(/\033\[[0-9;]*[A-Za-z]/, "") }
      /^(diff |index |new file|deleted file|old mode|new mode)|^\+\+\+|^---/ { print d $0 z; next } /^\+/ { print g $0 z; next } /^-/ { print r $0 z; next } /^@@/ { print c $0 z; next } { print }' 
    [ "$(printf '%s\n' "$diff" | wc -l)" -gt 200 ] && info "  ${C_D}… (chezmoi diff pour tout voir)${C_Z}"
    info ""
    if [ "$yes" = 0 ] && ! ask_yn "  Appliquer ?" o; then "$refus" "$@"; return 0; fi
  fi
  if ! dotfiles_apply; then
    if [ -f "$UPDATE_PREV" ]; then die "chezmoi apply a échoué → revenir à la version précédente : dotfiles update --revenir"; fi
    die "chezmoi apply a échoué"
  fi
  rm -f "$UPDATE_SUSPENDED"
  ok "dotfiles $(dotfiles_version) appliqué"
  update_modules "$yes"
  shell_reload_mark
  status_compute >/dev/null 2>&1 || true; menubar_ping
}

# ── Mode Homebrew (ADR 0020) ─────────────────────────────────────────────────
# La source est la copie de Homebrew (opt/dotfiles/libexec, lien stable d'une version à l'autre). Avant chaque
# brew upgrade, la version en place est copiée dans UPDATE_KEEP. Une nouvelle version refusée à l'aperçu, ou
# update --revenir, fait pointer sourceDir vers cette copie : plus rien n'applique de code non montré, comme le
# git reset du mode dépôt. Le update suivant rend la main à Homebrew.
UPDATE_KEEP="$DOTFILES_STATE_DIR/precedente"
brew_source() { printf '%s/opt/dotfiles/libexec' "$(brew --prefix 2>/dev/null)"; }
source_dir_set() { # source_dir_set CHEMIN — la première ligne sourceDir de la config chezmoi
  local tmp; tmp="$(mktemp "${CHEZMOI_CONFIG}.XXXXXX")" || return 1
  awk -v p="$1" 'BEGIN { q = "\"" } !done && /^[ \t]*sourceDir[ \t]*=/ { print "sourceDir = " q p q; done = 1; next } { print }' \
    "$CHEZMOI_CONFIG" > "$tmp" && mv "$tmp" "$CHEZMOI_CONFIG" || { rm -f "$tmp"; return 1; }
}

update_brew() { # update_brew YES
  local yes="$1" opt src cur latest news
  need_brew
  opt="$(brew_source)"
  [ -f "$opt/VERSION" ] || die "dotfiles n'est plus installé par Homebrew ($opt) → brew install datichb/tap/dotfiles"
  src="$(repo_dir)"
  if [ "$src" != "$opt" ]; then   # version précédente en place (refus ou --revenir) : Homebrew reprend la main
    source_dir_set "$opt" || die "Config chezmoi non modifiable ($CHEZMOI_CONFIG)"
    src="$opt"
  fi
  cur="$(repo_version)"
  brew pin dotfiles >/dev/null 2>&1   # pour une installation d'avant l'épinglage (ADR 0020)
  printf '  %s%sMise à jour de dotfiles%s  %s(Homebrew, %s)%s\n\n' "$C_B" "$C_C" "$C_Z" "$C_D" "$cur" "$C_Z"
  step "brew update"
  HOMEBREW_NO_ENV_HINTS=1 brew update --quiet >/dev/null 2>&1 || warn "  brew update a échoué (réseau ?) : je compare avec la dernière version connue du tap"
  latest="$(brew_latest)"
  if [ -n "$latest" ] && [ "$latest" != "$cur" ]; then
    info "  ${C_B}Nouvelle version : $cur → $latest${C_Z}  ${C_D}(https://github.com/datichb/dotfiles-publication/releases/tag/$latest)${C_Z}"
    if [ "$yes" = 0 ] && ! ask_yn "  L'installer ?" o; then info "  Rien n'est changé. Plus tard : dotfiles update"; return 0; fi
    rm -rf "$UPDATE_KEEP"; mkdir -p "$UPDATE_KEEP"
    cp -R "$src/." "$UPDATE_KEEP/" || die "Copie de la version en place impossible ($UPDATE_KEEP) : rien n'est changé"
    step "brew upgrade dotfiles"
    # Épinglée hors de dotfiles update (aucun brew upgrade ne la touche) : désépinglée le temps de cette mise à jour
    brew unpin dotfiles >/dev/null 2>&1
    HOMEBREW_NO_ENV_HINTS=1 brew upgrade dotfiles >/dev/null 2>&1 || { brew pin dotfiles >/dev/null 2>&1; die "brew upgrade dotfiles a échoué : rien n'est appliqué"; }
    brew pin dotfiles >/dev/null 2>&1
    printf '%s\n' "$cur" > "$UPDATE_PREV"
    ok "dotfiles $(repo_version) installé par Homebrew"
    news="$(news_files "$UPDATE_KEEP/NOUVEAUTES.md" "$src/NOUVEAUTES.md")"
    if [ -n "$news" ]; then info ""; info "  ${C_B}Ce qui change pour toi${C_Z}"; printf '%s\n' "$news" | news_print; info ""; fi
  elif [ "$(dotfiles_version)" = "$cur" ]; then
    rm -f "$UPDATE_SUSPENDED"
    ok "Déjà à jour ($cur)"; status_mark_dotfiles_current; update_modules "$yes"; menubar_ping; return 0
  else
    ok "dotfiles $cur installé par Homebrew, pas encore appliqué sur ce Mac"
  fi
  update_preview_apply "$yes" update_refused_brew
}

# update --vers-homebrew : d'un clone au mode Homebrew. La formule est installée si besoin et épinglée, la config
# pointe vers sa copie ; l'aperçu, puis l'application. Le clone n'est pas touché.
update_to_brew() { # update_to_brew YES
  local yes="$1" old opt
  if repo_brew; then ok "dotfiles est déjà installé par Homebrew ($(repo_version)) : dotfiles update pour le mettre à jour"; return 0; fi
  need_brew
  old="$(repo_dir)"; opt="$(brew_source)"
  printf '  %s%sPasser à Homebrew%s  %s%s → %s%s\n\n' "$C_B" "$C_C" "$C_Z" "$C_D" "${old:-?}" "$opt" "$C_Z"
  if [ ! -f "$opt/VERSION" ]; then
    if [ "$yes" = 0 ] && ! ask_yn "  Installer dotfiles par Homebrew (brew install datichb/tap/dotfiles) ?" o; then info "  Rien n'est changé."; return 0; fi
    step "brew install datichb/tap/dotfiles"
    HOMEBREW_NO_ENV_HINTS=1 brew install datichb/tap/dotfiles >/dev/null 2>&1 && [ -f "$opt/VERSION" ] \
      || die "brew install datichb/tap/dotfiles a échoué (brew update, puis relance) : rien n'est changé"
  fi
  brew pin dotfiles >/dev/null 2>&1
  info "  Ton clone : $(repo_version) ; la copie de Homebrew : $(tr -d '[:space:]' < "$opt/VERSION")"
  source_dir_set "$opt" || die "Config chezmoi non modifiable ($CHEZMOI_CONFIG)"
  update_preview_apply "$yes" update_refused_to_brew "$old"
  [ "$(repo_dir)" = "$opt" ] || return 0
  info "  ${C_D}Ton clone ($old) ne sert plus à dotfiles : garde-le pour y contribuer, ou supprime-le. Mises à jour : dotfiles update.${C_Z}"
}
update_refused_to_brew() { # update_refused_to_brew ANCIENNE_SOURCE
  source_dir_set "$1" || die "Config chezmoi non modifiable ($CHEZMOI_CONFIG)"
  info "  Rien n'est appliqué : dotfiles reste sur ton clone ($1). Plus tard : dotfiles update --vers-homebrew"
}

update_refused_brew() {
  if [ -f "$UPDATE_KEEP/VERSION" ]; then
    source_dir_set "$UPDATE_KEEP" || die "Config chezmoi non modifiable ($CHEZMOI_CONFIG)"
    info "  Rien n'est appliqué : ce Mac garde $(repo_version) en attendant. Plus tard : dotfiles update"
  else
    info "  Rien n'est appliqué. Plus tard : dotfiles update"
  fi
}

update_revert_brew() { # update_revert_brew YES
  local yes="$1" src cur prev news
  [ -f "$UPDATE_KEEP/VERSION" ] || die "Aucune version précédente gardée (elle l'est à chaque dotfiles update qui en installe une nouvelle)"
  src="$(repo_dir)"; cur="$(repo_version)"; prev="$(tr -d '[:space:]' < "$UPDATE_KEEP/VERSION")"
  [ "$src" != "$UPDATE_KEEP" ] || die "Ce Mac est déjà sur la version précédente ($prev)"
  printf '  %s%sRetour à la version précédente%s  %s%s → %s%s\n\n' "$C_B" "$C_C" "$C_Z" "$C_D" "$cur" "$prev" "$C_Z"
  news="$(news_files "$UPDATE_KEEP/NOUVEAUTES.md" "$src/NOUVEAUTES.md")"
  [ -z "$news" ] || { info "  Ce que tu perds en revenant :"; printf '%s\n' "$news" | news_print; }
  info ""
  if [ "$yes" = 0 ] && ! ask_yn "  Revenir à $prev et l'appliquer ?" o; then info "  Rien n'est changé."; return 0; fi
  source_dir_set "$UPDATE_KEEP" || die "Config chezmoi non modifiable ($CHEZMOI_CONFIG)"
  if ! dotfiles_apply; then source_dir_set "$src"; die "chezmoi apply a échoué sur la version précédente : rien n'est changé"; fi
  mkdir -p "$DOTFILES_STATE_DIR"; printf '%s\n' "$cur" > "$UPDATE_SUSPENDED"; rm -f "$UPDATE_PREV"
  ok "dotfiles $(repo_version) réappliqué (version précédente)"
  shell_reload_mark
  info "  ${C_D}Mises à jour suspendues : la version écartée sera reproposée au prochain dotfiles update.${C_Z}"
  status_compute >/dev/null 2>&1 || true; menubar_ping
}

# Clés qui autorisent les mises à jour de dotfiles (figées sur ce Mac)
cmd_trust() {
  local d n
  case "${1:-show}" in
    init) shift; case "${1:-}" in ""|--force) ;; *) die "Usage : dotfiles trust [init [--force]]" ;; esac
          trust_init "$@" || die "Clés de confiance non figées"; ok "Clés de confiance figées dans $(trust_dir)" ;;
    show|"") ;;
    *) die "Usage : dotfiles trust [init [--force]]" ;;
  esac
  if repo_brew; then
    info "Installé par Homebrew : chaque version est vérifiée par son empreinte, écrite dans la formule du tap (ADR 0020). Les clés de confiance servent au mode dépôt (un clone git)."
    return 0
  fi
  d="$(trust_dir)"
  [ -d "$d" ] || { info "Aucune clé figée : elles le seront au prochain dotfiles update (ou dotfiles trust init)."; return 0; }
  n="$(grep -c 'ssh-' "$d/allowed_signers" 2>/dev/null)"
  info "Clés de confiance de ce Mac ($d)"
  info "  clés de signature SSH : ${n:-0}$([ "${n:-0}" = 0 ] && echo "  (aucune : seules les fusions GitHub passent)")"
  if [ -s "$d/github.gpg" ]; then info "  clé de GitHub (fusions de pull request) : oui, empreinte ${DOTFILES_GITHUB_FPR}"
  else info "  clé de GitHub : absente → les fusions faites sur GitHub sont refusées (dotfiles trust init --force)"; fi
}

cmd_upgrade() {
  need_brew
  export HOMEBREW_NO_ENV_HINTS=1
  if [ -n "${1:-}" ]; then
    # Un seul paquet (formule ou app) : celui choisi dans le menu
    valid_app "$1" || die "Nom invalide : $1"
    [ "${1##*/}" != dotfiles ] || die "dotfiles se met à jour par dotfiles update (aperçu, retour possible), pas par brew upgrade"
    step "brew upgrade $1"
    brew upgrade "$1" || die "Mise à jour de $1 échouée"
    ok "$1 à jour"
  else
    step "brew update && brew upgrade"
    brew update >/dev/null 2>&1; brew upgrade || warn "brew upgrade a rencontré des erreurs"
    if command -v mise >/dev/null 2>&1; then
      step "mise upgrade"
      (cd "$HOME" && mise upgrade) || warn "mise upgrade a rencontré des erreurs"
    fi
    ok "Mises à jour faites"
  fi
  status_compute >/dev/null 2>&1 || true; menubar_ping
}
