#!/bin/bash
# Installation complète sur un nouveau Mac :  ./install.sh
# Relançable sans risque : ce qui existe déjà est conservé.
set -o pipefail
REPO="$(cd "$(dirname "$0")" && pwd -P)"
# shellcheck source=home/dot_local/lib/dotfiles/common.sh
. "$REPO/home/dot_local/lib/dotfiles/common.sh"

FROM=""
case "${1:-}" in
  --from) [ -n "${2:-}" ] || die "Usage : ./install.sh [--from <export.toml|export.toml.age>]"
          FROM="$(cd "$(dirname "$2")" 2>/dev/null && pwd -P)/$(basename "$2")"; [ -f "$FROM" ] || die "Fichier introuvable : $2"
          export_encrypted "$FROM" || import_check "$FROM" ;;
  "") ;;
  *) die "Usage : ./install.sh [--from <export.toml|export.toml.age>]" ;;
esac
[ "$(uname -s)" = Darwin ] || die "Ce script est prévu pour macOS."
command -v brew >/dev/null 2>&1 || die "Homebrew est requis : https://brew.sh"
# Installé par Homebrew (ADR 0020) : la config pointe vers le lien stable opt/dotfiles/libexec, pas vers le dossier
# de cette version (Cellar/dotfiles/<version>/libexec), qu'un brew upgrade remplace.
SRC="$REPO"
case "$REPO" in
  */Cellar/dotfiles/*/libexec) SRC="$(brew --prefix)/opt/dotfiles/libexec"
    [ -f "$SRC/VERSION" ] || die "Copie de Homebrew introuvable ($SRC) : brew reinstall datichb/tap/dotfiles"
    # Épinglée : seul dotfiles update la met à jour (aperçu, retour possible), aucun brew upgrade
    brew pin dotfiles >/dev/null 2>&1 || true ;;
esac

info "1/6 · Outils du socle"
brew bundle --file "$REPO/home/dot_config/dotfiles/Brewfile.socle" || die "brew bundle a échoué"

# Export chiffré (dotfiles export --chiffre) : age vient du socle ; déchiffré une fois, retiré à la fin
if [ -n "$FROM" ] && export_encrypted "$FROM"; then
  export_open "$FROM"; FROM="$EXPORT_PLAIN"; trap 'export_close' EXIT
  import_check "$FROM"
fi

info "2/6 · Config chezmoi"
if [ -f "$CHEZMOI_CONFIG" ]; then
  ok "Config existante conservée : $CHEZMOI_CONFIG"
  cur="$(awk -F'"' '/^[ \t]*sourceDir[ \t]*=/ { print $2; exit }' "$CHEZMOI_CONFIG")"
  [ -z "$cur" ] || [ "$cur" = "$SRC" ] || \
    die "La config pointe vers $cur, pas vers ce dossier ($SRC). Corrige « sourceDir » dans $CHEZMOI_CONFIG ou lance install.sh depuis $cur."
elif [ -n "$FROM" ]; then
  mkdir -p "$(dirname "$CHEZMOI_CONFIG")"
  { printf 'sourceDir = "%s"\n\n' "$SRC"; data_section "$FROM"; } > "$CHEZMOI_CONFIG"
  ok "Config reprise de l'export : $FROM"
else
  # shellcheck disable=SC2088  # tilde écrit tel quel dans la config, développé à l'usage (expand_tilde)
  ask root "Dossier de travail" "~/workspace"
  # shellcheck disable=SC2154  # root est rempli par ask
  valid_text "$root" || die "Chemin invalide"
  mkdir -p "$(dirname "$CHEZMOI_CONFIG")"
  printf 'sourceDir = "%s"\n\n[data]\nworkspace_root = "%s"\n' "$SRC" "$root" > "$CHEZMOI_CONFIG"
  ok "Config créée : $CHEZMOI_CONFIG"
fi

info "3/6 · Sauvegarde des fichiers existants"
backup="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
chezmoi managed --include=files --path-style=absolute 2>/dev/null | while IFS= read -r f; do
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    mkdir -p "$backup$(dirname "${f#"$HOME"}")" && cp -p "$f" "$backup${f#"$HOME"}"
  fi
done
[ -d "$backup" ] && ok "Anciens fichiers copiés dans $backup" || ok "Rien à sauvegarder"

info "4/6 · Déploiement"
chezmoi apply || die "chezmoi apply a échoué"
export PATH="$HOME/.local/bin:$PATH"

info "5/6 · Trousseau dédié"
secret init || die "Trousseau non créé"

if [ -n "$FROM" ]; then
  info "6/6 · Réimport : jetons, outils et catalogue"
  dotfiles import "$FROM" || die "Réimport incomplet : relance « dotfiles import $FROM »"
  trust_init || warn "Clés de confiance non figées : dotfiles trust init"
  exit 0
fi
info "6/6 · Comptes et outils"
while ask_yn "Ajouter un compte (GitHub, GitLab, LiteLLM ou Bedrock) ?" n; do
  dotfiles account add --no-apply || warn "Compte non ajouté"
done
if ask_yn "Installer Node (via mise) ?" o; then
  dotfiles runtime add node --no-apply || warn "Node non configuré"
  ask_yn "Ajouter yarn ?" n && { dotfiles runtime add yarn --no-apply || warn "yarn non configuré"; }
  ask_yn "Ajouter pnpm ?" n && { dotfiles runtime add pnpm --no-apply || warn "pnpm non configuré"; }
fi
if ask_yn "Installer Python (via mise) ?" n; then
  dotfiles runtime add python --no-apply || warn "Python non configuré"
fi
ask_yn "Configurer Claude Code ?" o && { dotfiles tool add claude-code --no-apply || warn "Claude Code non configuré"; }
ask_yn "Configurer opencode ?" o && { dotfiles tool add opencode --no-apply || warn "opencode non configuré"; }
chezmoi apply || die "chezmoi apply a échoué"
trust_init || warn "Clés de confiance non figées : dotfiles trust init"
if ask_yn "Activer le module brain (contexte, mémoire et skills pour tes agents IA ; en local, ou dans ton propre dépôt git pour plusieurs machines) ?" n; then
  # Après l'apply : les identifiants git du dossier du compte sont en place pour le clone
  dotfiles module add brain || warn "Module brain non activé : dotfiles module add brain plus tard"
fi
if [ -n "$(toml_apps)" ]; then dotfiles app sync || warn "Catalogue incomplet : relance « dotfiles app sync »"; fi
(cd "$HOME" && mise install) || warn "mise install a échoué : relance « mise install » plus tard"

cat <<'MSG'

✓ Installation terminée.
  · Ouvre un nouveau terminal, puis lance : dotfiles doctor
  · Temps de démarrage du shell : dotfiles bench
  · Ajouter un compte plus tard : dotfiles account add
  · Installer un outil : dotfiles app add <nom> (il rejoint ton catalogue)
MSG
