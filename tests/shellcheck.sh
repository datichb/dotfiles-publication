#!/bin/bash
# shellcheck au niveau « warning » sur le code livré (home/, install.sh), l'outil de publication et les scripts de la CI : *.sh, *.bash et les scripts dont la première
# ligne appelle sh ou bash. Pas les modèles chezmoi (*.tmpl, syntaxe Go), ni zsh (que shellcheck ne lit pas), ni tests/ :
# leurs variables ne sont lues que dans les conditions passées à check, que shellcheck croit inutilisées.
# Lancé par la CI (#53) ; à la main : tests/shellcheck.sh. Réglages communs : .shellcheckrc
set -u
cd "$(dirname "$0")/.." || exit 2
command -v shellcheck >/dev/null || { echo "shellcheck absent (brew install shellcheck)"; exit 2; }
files=()
while IFS= read -r -d '' f; do
  case "$f" in
    *.tmpl) ;;
    *.sh|*.bash) files+=("$f") ;;
    *) [ -f "$f" ] && head -n 1 "$f" 2>/dev/null | grep -qE '^#!.*[/ ](ba)?sh( |$)' && files+=("$f") ;;
  esac
done < <(git ls-files -z -- home install.sh publication .github/scripts)
shellcheck -S warning "${files[@]}" && echo "shellcheck : ${#files[@]} scripts, aucun avertissement"
