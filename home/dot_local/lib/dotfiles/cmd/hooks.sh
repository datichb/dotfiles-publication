# shellcheck shell=bash
# ── Hooks des projets (husky) à côté de ceux de dotfiles (ADR 0017) ──────────
# Rien dans ce que le projet versionne : .git/ (config, info/exclude), ~/.config/husky/init.sh (le relais,
# posé par chezmoi) et un mise.local.toml exclu de git par .git/info/exclude.

HOOKS_MARK="# dotfiles hooks (ADR 0017)"

# Le relais de dotfiles est-il en place ? (husky 9 le charge avant chaque hook d'un projet)
husky_relay_ok() { grep -q "ADR 0017" "${XDG_CONFIG_HOME:-$HOME/.config}/husky/init.sh" 2>/dev/null; }

# husky lit ${XDG_CONFIG_HOME:-~/.config}/husky/init.sh, chezmoi pose le relais dans ~/.config : avec un XDG_CONFIG_HOME
# ailleurs, le relais y est lié. Jamais par-dessus un init.sh qui existe déjà là-bas.
husky_relay_link() {
  local want="${XDG_CONFIG_HOME:-$HOME/.config}/husky/init.sh" own="$HOME/.config/husky/init.sh"
  [ "$want" != "$own" ] && [ ! -e "$want" ] && [ ! -L "$want" ] && grep -q "ADR 0017" "$own" 2>/dev/null || return 1
  mkdir -p "${want%/*}" && ln -s "$own" "$want"
}

# husky_major DÉPÔT → version majeure de husky déclarée par le package.json (vide si aucune)
husky_major() {
  [ -f "$1/package.json" ] || return 0
  jq -r '(.devDependencies.husky // .dependencies.husky // "") | tostring' "$1/package.json" 2>/dev/null \
    | sed -E 's/^[^0-9]*([0-9]+).*/\1/; /^[0-9]+$/!d'
}

# hooks_scan → dépôts de ~/workspace dont les hooks demandent attention, en TSV : dossier, état, hooksPath.
# États : actif (husky 9 + relais, gitleaks tourne), sans-pre-commit (idem, mais husky ne lance rien au
# commit), inactif (hooks husky jamais activés sur ce Mac), masque (un hooksPath local cache ceux de dotfiles).
hooks_scan() {
  [ -d "$HOME/workspace" ] || return 0
  local f r hp st relay=0
  husky_relay_ok && relay=1
  find "$HOME/workspace" -maxdepth 5 -name node_modules -prune -o -path '*/.git/config' -type f -print 2>/dev/null |
    while IFS= read -r f; do
      r="${f%/.git/config}"
      hp="$(git config --file "$f" --get core.hooksPath 2>/dev/null)"
      # shellcheck disable=SC2088  # la valeur littérale « ~/… » que git garde telle quelle
      case "$hp" in "$HOME/.config/git/hooks"|"~/.config/git/hooks") hp="" ;; esac
      if [ -d "$r/.husky" ]; then
        if [ -z "$hp" ]; then st=inactif
        elif [ "$hp" = .husky/_ ] && [ -f "$r/.husky/_/h" ] && [ $relay = 1 ]; then
          if [ -f "$r/.husky/pre-commit" ]; then st=actif; else st=sans-pre-commit; fi
        else st=masque; fi
      elif [ -n "$hp" ]; then st=masque
      else continue; fi
      printf '%s\t%s\t%s\n' "$r" "$st" "$hp"
    done
}

# Les hooks du projet lancent-ils des outils du projet absents du Mac (projet conteneurisé) ?
husky_needs_deps() {
  [ -d "$1/node_modules" ] && return 1
  find "$1/.husky" -maxdepth 1 -type f ! -name '.*' -exec cat {} + 2>/dev/null \
    | grep -v '^[[:space:]]*#' | grep -Eq '(^|[[:space:];&|(])(npx|npm|yarn|pnpm|bunx?)([[:space:]]|$)'
}

cmd_hooks() {
  case "${1:-}" in
    ""|list|ls) cmd_hooks_list ;;
    activer|on) shift; cmd_hooks_activer "$@" ;;
    *) die "Usage : dotfiles hooks [list] | dotfiles hooks activer [dossier] [--retirer]" ;;
  esac
}

cmd_hooks_list() {
  local rows; rows="$(hooks_scan)"
  section "Hooks des projets" "$(printf '%s\n' "$rows" | grep -c .)"
  info "  ${C_D}Ceux de dotfiles (gitleaks au commit) tournent partout ; ici, les dépôts qui ont les leurs.${C_Z}"
  [ -n "$rows" ] || { empty "Aucun dépôt avec ses propres hooks dans ~/workspace"; return 0; }
  printf '%s\n' "$rows" | while IFS="$(printf '\t')" read -r r st hp; do
    case "$st" in
      actif) ok "${r#"$HOME"/workspace/}  ${C_D}husky actif, gitleaks relayé${C_Z}" ;;
      sans-pre-commit) warn "${r#"$HOME"/workspace/} : husky actif sans .husky/pre-commit, gitleaks ne tourne pas au commit" ;;
      inactif) info "  ${C_Y}!${C_Z} ${r#"$HOME"/workspace/} : hooks husky inactifs sur ce Mac  ${C_D}→ dotfiles hooks activer $r${C_Z}" ;;
      *) warn "${r#"$HOME"/workspace/} : core.hooksPath = $hp masque gitleaks  ${C_D}(docs/depannage.md, Hooks git)${C_Z}" ;;
    esac
  done
}

cmd_hooks_activer() {
  local dir="" rm=0 a repo excl ml maj tools
  for a in "$@"; do case "$a" in --retirer|--remove) rm=1 ;; -*) die "Option inconnue : $a" ;; *) dir="$a" ;; esac; done
  repo="$(cd "${dir:-.}" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null)" || die "Pas un dépôt git : ${dir:-.}"
  excl="$(git -C "$repo" rev-parse --git-path info/exclude)"; case "$excl" in /*) ;; *) excl="$repo/$excl" ;; esac
  ml="$repo/mise.local.toml"

  if [ $rm = 1 ]; then
    git -C "$repo" config --local --unset core.hooksPath 2>/dev/null || true
    if [ -f "$ml" ] && head -1 "$ml" | grep -qF "$HOOKS_MARK"; then rm -f "$ml"; fi
    if [ -f "$excl" ] && grep -qxF "$HOOKS_MARK" "$excl"; then
      awk -v m="$HOOKS_MARK" '$0 == m { skip = 1; next } skip && $0 == "mise.local.toml" { skip = 0; next } { skip = 0; print }' "$excl" > "$excl.t" && mv "$excl.t" "$excl"
    fi
    ok "Hooks du projet désactivés dans $repo : seuls ceux de dotfiles tournent (gitleaks)"
    return 0
  fi

  [ -d "$repo/.husky" ] || die "$repo n'a pas de hooks husky (pas de dossier .husky/) : rien à activer"
  maj="$(husky_major "$repo")"
  [ -z "$maj" ] || [ "$maj" -ge 9 ] || die "husky $maj : non géré, husky 9 seulement (ADR 0017). Sans relais, gitleaks serait masqué dans ce dépôt"
  if ! husky_relay_ok && husky_relay_link; then info "  ${C_D}Relais lié dans $XDG_CONFIG_HOME/husky (XDG_CONFIG_HOME : husky le cherche là)${C_Z}"; fi
  husky_relay_ok || die "Relais de dotfiles absent de ${XDG_CONFIG_HOME:-$HOME/.config}/husky/init.sh, où husky le cherche → dotfiles update"
  section "Hooks de $(basename "$repo")" "husky, sans rien changer à ce que le projet versionne"
  if [ -x "$repo/node_modules/.bin/husky" ]; then
    (cd "$repo" && ./node_modules/.bin/husky >/dev/null) || die "husky n'a pas pu activer les hooks"
    info "  ${C_D}husky du projet (node_modules)${C_Z}"
  else
    command -v mise >/dev/null 2>&1 || die "mise absent : brew install mise"
    git -C "$repo" ls-files --error-unmatch mise.local.toml >/dev/null 2>&1 \
      && die "mise.local.toml est versionné par le projet : je n'y touche pas. Installe husky à la main (npx husky)"
    [ -f "$ml" ] || printf '%s : husky pour ce projet seulement, exclu de git. dotfiles hooks activer --retirer le retire.\n' "$HOOKS_MARK" > "$ml"
    if ! git -C "$repo" check-ignore -q mise.local.toml 2>/dev/null; then
      mkdir -p "$(dirname "$excl")"; printf '%s\nmise.local.toml\n' "$HOOKS_MARK" >> "$excl"
    fi
    tools="npm:husky@${maj:-9}"
    (cd "$repo" && mise which node >/dev/null 2>&1) || tools="node@lts $tools"
    # shellcheck disable=SC2086  # $tools : une liste d'outils, découpée exprès
    (cd "$repo" && mise trust "$ml" >/dev/null 2>&1 && mise use --path "$ml" $tools >/dev/null) \
      || die "Installation de husky pour ce projet impossible (mise use --path $ml $tools)"
    (cd "$repo" && mise exec -- husky >/dev/null) || die "husky n'a pas pu activer les hooks"
    info "  ${C_D}husky installé pour ce projet seulement : $ml (exclu de git par .git/info/exclude)${C_Z}"
  fi
  [ "$(git -C "$repo" config --local --get core.hooksPath)" = .husky/_ ] || die "husky n'a pas activé les hooks (core.hooksPath)"
  ok "Hooks du projet actifs ; ceux de dotfiles (gitleaks) passent avant, par le relais"
  [ -n "$(git -C "$repo" status --porcelain --ignored=no 2>/dev/null)" ] && info "  ${C_D}(les fichiers modifiés que tu vois dans git status étaient déjà là)${C_Z}"
  [ -f "$repo/.husky/pre-commit" ] || warn "Pas de .husky/pre-commit : husky ne lance rien au commit, gitleaks non plus"
  if husky_needs_deps "$repo"; then
    warn "Les hooks lancent des outils du projet (npx, npm, yarn…) et ce Mac n'a pas ses node_modules (projet conteneurisé ?) : ils échoueront"
    info "    ${C_D}Fais-les passer par le conteneur dans .husky/ (fichier commité : décision d'équipe), ou dotfiles hooks activer --retirer${C_Z}"
  fi
  return 0
}
