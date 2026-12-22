# shellcheck shell=sh
# Généré par dotfiles (ADR 0017) — ne pas modifier : dotfiles le réécrit à chaque apply.
# Relais : husky 9 charge ce fichier (avec « . ») avant chaque hook d'un projet ($n : nom du hook,
# "$@" : ses arguments). On y lance le hook de dotfiles du même nom (gitleaks au commit), sans sa
# chaîne vers .git/hooks : le projet garde ses hooks, rien ne tourne deux fois. Un refus arrête le hook.
if [ -z "${DOTFILES_HUSKY_RELAIS:-}" ]; then
  __dfn="${n:-$(basename "$0")}"
  # Les hooks de dotfiles sont là où les met ~/.gitconfig (core.hooksPath), quel que soit XDG_CONFIG_HOME
  __dfh="$HOME/.config/git/hooks/$__dfn"
  if [ -x "$__dfh" ]; then
    case "$__dfn" in
      pre-push|post-rewrite)
        # Ces hooks lisent leur entrée : on la garde pour la rendre ensuite au hook du projet
        __dfin="$(mktemp "${TMPDIR:-/tmp}/dotfiles-husky.XXXXXX")" || exit 1
        cat > "$__dfin"
        DOTFILES_HUSKY_RELAIS=1 DOTFILES_NO_CHAIN=1 "$__dfh" "$@" < "$__dfin" || { __dfc=$?; rm -f "$__dfin"; exit "$__dfc"; }
        exec < "$__dfin"; rm -f "$__dfin" ;;
      *) DOTFILES_HUSKY_RELAIS=1 DOTFILES_NO_CHAIN=1 "$__dfh" "$@" < /dev/null || exit $? ;;
    esac
  fi
  unset __dfn __dfh __dfin __dfc
fi
