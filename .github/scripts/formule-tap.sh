#!/bin/bash
# Écrit Formula/dotfiles.rb pour une version publiée (ADR 0020) : l'archive de l'étiquette et son empreinte.
# Lancé par .github/workflows/version.yml après la release, dans un clone du tap ; testé par tests/parties/03-update.sh.
#
#   .github/scripts/formule-tap.sh VERSION DÉPÔT DOSSIER_DU_TAP [ARCHIVE_LOCALE]
#
#   VERSION         vAAAA.MM.JJ[.N], comme le fichier VERSION
#   DÉPÔT           propriétaire/nom du dépôt public (github.repository)
#   ARCHIVE_LOCALE  tests : l'archive déjà téléchargée, au lieu de la récupérer chez GitHub
# Sortie : « changée » si la formule a changé, « inchangée » sinon. Compatible bash 3.2.
set -eu
v="${1:?VERSION}"; repo="${2:?DÉPÔT}"; tap="${3:?DOSSIER_DU_TAP}"; locale="${4:-}"
case "$v" in
  v[0-9][0-9][0-9][0-9].[0-9][0-9].[0-9][0-9]|v[0-9][0-9][0-9][0-9].[0-9][0-9].[0-9][0-9].[0-9]*) ;;
  *) echo "Version refusée : $v" >&2; exit 1 ;;
esac
url="https://github.com/$repo/archive/refs/tags/$v.tar.gz"
if [ -n "$locale" ]; then
  sum="$(shasum -a 256 "$locale" 2>/dev/null || sha256sum "$locale")"
else
  tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
  curl -fsSL --retry 3 -o "$tmp" "$url"
  sum="$(shasum -a 256 "$tmp" 2>/dev/null || sha256sum "$tmp")"
fi
sum="${sum%% *}"
case "$sum" in *[!0-9a-f]*|"") echo "Empreinte illisible" >&2; exit 1 ;; esac
[ "${#sum}" = 64 ] || { echo "Empreinte illisible" >&2; exit 1; }
owner="${repo%%/*}"; name="${repo#*/}"
# La doc en ligne : le domaine du site (fichier CNAME du dépôt), sinon l'adresse GitHub Pages
racine="$(cd "$(dirname "$0")/../.." && pwd)"
site="https://$owner.github.io/$name/"; [ ! -s "$racine/CNAME" ] || site="https://$(tr -d '[:space:]' < "$racine/CNAME")/"
mkdir -p "$tap/Formula"
new="$(cat <<EOF
# Écrit par .github/scripts/formule-tap.sh de $repo à chaque version (ADR 0020) : ne pas modifier à la main.
class Dotfiles < Formula
  desc "Ton Mac prêt pour le travail en une commande"
  homepage "$site"
  url "$url"
  sha256 "$sum"
  license "MIT"

  depends_on "chezmoi"
  depends_on "git"
  depends_on :macos

  def install
    # Tout l'instantané, fichiers cachés compris (.chezmoiroot dit à chezmoi où est la config)
    libexec.install Dir.glob("*", File::FNM_DOTMATCH) - %w[. ..]
  end

  def caveats
    <<~TEXTE
      Pour installer la config de ton Mac (une fois) :
        #{opt_libexec}/install.sh
      Ensuite, les mises à jour : dotfiles update
    TEXTE
  end

  test do
    assert_path_exists libexec/"install.sh"
    assert_path_exists libexec/".chezmoiroot"
    assert_equal "v#{version}", (libexec/"VERSION").read.strip
  end
end
EOF
)"
f="$tap/Formula/dotfiles.rb"
if [ -f "$f" ] && [ "$(cat "$f")" = "$new" ]; then echo inchangée; exit 0; fi
printf '%s\n' "$new" > "$f"
echo changée
