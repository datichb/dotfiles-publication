# shellcheck shell=bash
# Partie « update » de tests/run.sh : mises à jour de dotfiles et signatures.
# Chargée par run.sh, qui fournit check, journey, new_mac et les autres fonctions communes (ADR 0008).

part_update() {
  new_mac
# gpg est requis (brew install gnupg) ; les signatures SSH ne se testent qu'avec un vrai ssh-keygen (le faux ne signe pas).
command -v gpg >/dev/null 2>&1 || { echo "gpg est requis pour les tests de signature (brew install gnupg)"; exit 2; }
tk="$T/confiance"; mkdir -p "$tk"; chmod 700 "$tk"
for k in gh autre; do
  mkdir -m 700 "$tk/$k"
  GNUPGHOME="$tk/$k" gpg --batch --quiet --pinentry-mode loopback --passphrase '' --quick-generate-key "$k <$k@t.example>" ed25519 sign never 2>/dev/null
done
gpg_fpr() { GNUPGHOME="$tk/$1" gpg --batch --with-colons --list-keys 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}'; }
GNUPGHOME="$tk/gh" gpg --batch --armor --export > "$tk/github.gpg" 2>/dev/null
export DOTFILES_TRUST_GITHUB_KEY="$tk/github.gpg" DOTFILES_TRUST_GITHUB_FPR="$(gpg_fpr gh)"
: > "$tk/signers"; export DOTFILES_TRUST_DIR="$tk/trust" DOTFILES_TRUST_SIGNERS="$tk/signers"
# Commit « fusionné par GitHub » (clé épinglée) ou signé par une autre clé ; les arguments vont à git commit
# Les commits « de GitHub » sont aussi des pull requests fusionnées (faux curl : $HOME/.mock-prs, #189)
export DOTFILES_UPDATE_REPO="t/dotfiles"
sc() { GNUPGHOME="$tk/gh" git -c gpg.format=openpgp -c user.signingkey="$(gpg_fpr gh)" commit -q -S "$@" && git rev-parse HEAD >> "$HOME/.mock-prs"; }
sc_web() { GNUPGHOME="$tk/gh" git -c gpg.format=openpgp -c user.signingkey="$(gpg_fpr gh)" commit -q -S "$@"; }   # signé par GitHub, sans PR
sc_autre() { GNUPGHOME="$tk/autre" git -c gpg.format=openpgp -c user.signingkey="$(gpg_fpr autre)" commit -q -S "$@"; }

journey "Je mets à jour dotfiles (dotfiles update)"
# Un dépôt « distant » local et un clone, à la place du vrai dépôt (sourceDir)
og="$T/origine.git"; src="$T/clone-dotfiles"; up="$T/autre-mac"
git init -q --bare -b main "$og"; git clone -q "$og" "$up" 2>/dev/null
( cd "$up" && git config user.email t@t.example && git config user.name T && echo v1 > f && git add f && git commit -qm "v1" && git push -q origin main )
git clone -q "$og" "$src"; ( cd "$src" && git config user.email t@t.example && git config user.name T )
cp "$cfg" "$T/cfg.avant-update"
python3 -c "import re,sys;p=sys.argv[1];s=open(p).read();open(p,'w').write(re.sub(r'(?m)^sourceDir = .*$', 'sourceDir = \"'+sys.argv[2]+'\"', s, count=1))" "$cfg" "$src"
( cd "$up" && echo v2 > f && printf '# Nouveautés\n\n## 20/12/2026\n- Une commande géniale range tes onglets.\n' > NOUVEAUTES.md && git add NOUVEAUTES.md && sc -am "Nouvelle commande géniale" && git push -q origin main )
export DOTFILES_NO_FETCH=0 DOTFILES_DIFF_CMD="echo ~/.zshrc modifié"
st() { S="$(dotfiles status --json)"; }
check "status et la barre des menus signalent la nouveauté du dépôt, avec ce qui change pour moi (NOUVEAUTES.md)" \
  'st; [ "$(js ".updates.dotfiles.behind")" = 1 ]' \
  'dotfiles status | grep -q "dotfiles : 1 nouveauté"' \
  'st; [ "$(js ".updates.dotfiles.news[0]")" = "Une commande géniale range tes onglets." ]' \
  'dotfiles menubar refresh >/dev/null 2>&1; m="$(bash "$HOME/.config/dotfiles/swiftbar/dotfiles.5m.sh")"; printf "%s\n" "$m" | grep -q "^dotfiles : 1 nouveauté" && printf "%s\n" "$m" | grep -q "^--Une commande géniale range tes onglets." && printf "%s\n" "$m" | grep -q "^--Mettre à jour dotfiles.*param1=update"'
out="$(printf 'n\n' | dotfiles update 2>&1)"
check "update : montre ce qui change pour moi plutôt que les commits, puis le diff, n'applique qu'avec mon accord ; un refus remet le dépôt où il était (régression)" \
  'has "$out" "Ce qui change pour toi"' 'has "$out" "· Une commande géniale range tes onglets."' '! has "$out" "Nouvelle commande géniale"' 'has "$out" "zshrc modifié"' 'has "$out" "Rien n.est appliqué, le dépôt revient à"' \
  '[ "$(cat "$src/f")" = v1 ]' '[ ! -f "$HOME/.local/state/dotfiles/update-prev" ]'
v1="$(git -C "$src" rev-parse HEAD)"
out="$(dotfiles update -y 2>&1)"
check "update -y : applique sans demander, et note la version d'avant" 'has "$out" "appliqué"' '[ ! -f "$HOME/.local/state/dotfiles/shell-reload" ]' \
  'tail -1 "$HOME/.mock-chezmoi-apply" | grep -q -- "--force" && tail -1 "$HOME/.mock-chezmoi-apply" | grep -q -- "--no-pager"' \
  '[ "$(cat "$src/f")" = v2 ] && [ "$(cat "$HOME/.local/state/dotfiles/update-prev")" = "$v1" ]'
git -C "$src" rev-parse --short HEAD > "$HOME/.config/dotfiles/version"   # le faux chezmoi ne pose pas la version
f="$HOME/.local/state/dotfiles/status.json"; jq '.updates.dotfiles.behind = 5 | .updates.dotfiles.pending_apply = true' "$f" > "$T/s.json" && cp "$T/s.json" "$f"
out="$(dotfiles update 2>&1)"; S="$(cat "$HOME/.local/state/dotfiles/status.json")"
check "update déjà à jour : rafraîchit seulement la rubrique dotfiles du cache" \
  'has "$out" "Déjà à jour"' '[ "$(printf "%s" "$S" | jq -r ".updates.dotfiles.behind")" = 0 ]' \
  '[ "$(printf "%s" "$S" | jq -r ".updates.dotfiles.pending_apply")" = false ]'
if zsh_or_skip "rechargement du shell après update"; then
  # La fonction dotfiles de zsh : après une mise à jour appliquée, exec zsh dans ce shell ; sinon, rien
  rl() { ZCACHE="$T/zc-rl" zsh -fic "source \"\$HOME/.config/zsh/functions.zsh\" 2>/dev/null; $1; print -r -- encore-la" </dev/null 2>/dev/null; }
  check "update depuis zsh : le shell se recharge tout seul (exec zsh), jamais pour une autre commande ni avec des tâches en cours" \
    'o="$(rl "dotfiles update --revenir -y >/dev/null")"; ! has "$o" encore-la && [ ! -f "$HOME/.local/state/dotfiles/shell-reload" ]' \
    'o="$(rl "dotfiles update -y >/dev/null")"; ! has "$o" encore-la' \
    'has "$(rl "dotfiles help >/dev/null")" encore-la' \
    'o="$(rl "sleep 3 & dotfiles update --revenir -y >/dev/null")"; has "$o" encore-la && has "$o" "Rouvre le Terminal"; dotfiles update -y >/dev/null 2>&1; true'
fi
git -C "$src" rev-parse --short HEAD > "$HOME/.config/dotfiles/version"
n_apply="$(wc -l < "$HOME/.mock-chezmoi-apply")"
out="$(printf 'o\n' | dotfiles update --revenir 2>&1)"
check "update --revenir : montre ce qui est retiré, revient à la version d'avant et l'applique" \
  'has "$out" "Ce que tu perds en revenant"' 'has "$out" "· Une commande géniale range tes onglets."' 'has "$out" "réappliqué (version précédente)"' '[ "$(cat "$src/f")" = v1 ]' \
  '[ "$(wc -l < "$HOME/.mock-chezmoi-apply")" -gt "$n_apply" ]'
check "après un retour : status et la barre des menus disent « mises à jour suspendues » ; un second retour est refusé" \
  'st; [ "$(js ".updates.dotfiles.suspended")" = "$(git -C "$src" rev-parse --short=7 origin/main)" ]' \
  'dotfiles status | grep -q "version précédente active, mises à jour suspendues"' \
  'dotfiles menubar refresh >/dev/null 2>&1; bash "$HOME/.config/dotfiles/swiftbar/dotfiles.5m.sh" | grep -q "mises à jour suspendues.*param1=update"' \
  'o="$(dotfiles update --revenir -y 2>&1)"; [ $? != 0 ] && has "$o" "Aucune version précédente"'
out="$(dotfiles update -y 2>&1)"
check "update reprend : la version écartée est reproposée, appliquée, la suspension levée" \
  'has "$out" "· Une commande géniale range tes onglets."' '[ "$(cat "$src/f")" = v2 ]' '[ ! -f "$HOME/.local/state/dotfiles/update-suspendu" ]' \
  'st; [ "$(js ".updates.dotfiles.suspended")" = "" ]'
( cd "$up" && git pull -q && echo v2b > f && sc -am "Version qui casse" && git push -q origin main )
out="$(DOTFILES_APPLY_CMD=false dotfiles update -y 2>&1)"; rc=$?
check "chezmoi apply échoue pendant une mise à jour : le retour est proposé, et il marche" \
  '[ $rc != 0 ]' 'has "$out" "dotfiles update --revenir"' \
  'dotfiles update --revenir -y >/dev/null 2>&1' '[ "$(cat "$src/f")" = v2 ]'
echo local > "$src/f"
check "update refusé : modifications locales, branche autre que main, dépôts divergents" \
  'out="$(dotfiles update -y 2>&1)"; [ $? != 0 ] && has "$out" "Modifications locales"' \
  'git -C "$src" checkout -q -- f; git -C "$src" switch -q -c essai; ! dotfiles update -y >/dev/null 2>&1; git -C "$src" switch -q main' \
  '( cd "$src" && echo a > g && git add g && git commit -qm local ); ( cd "$up" && echo v3 > f && sc -am v3 && git push -q origin main ); out="$(dotfiles update -y 2>&1)"; [ $? != 0 ] && has "$out" "divergé"' \
  '[ "$(cat "$src/f")" = v2 ]'
cp "$T/cfg.avant-update" "$cfg"; export DOTFILES_NO_FETCH=1; unset DOTFILES_DIFF_CMD

journey "Les mises à jour exigent des commits signés (dotfiles update)"
cp "$cfg" "$T/cfg.avant-trust"
export DOTFILES_NO_FETCH=0 DOTFILES_DIFF_CMD="echo ~/.zshrc modifié"
# mkrepo NOM : dépôt « distant », « autre Mac » (qui pousse) et clone installé (de confiance) ; sourceDir → clone
mkrepo() {
  git init -q --bare -b main "$T/$1.git"; git clone -q "$T/$1.git" "$T/$1-up" 2>/dev/null
  ( cd "$T/$1-up" && git config user.email t@t.example && git config user.name T && echo v1 > f && git add f && git commit -qm base && git push -q origin main )
  git clone -q "$T/$1.git" "$T/$1-src"; ( cd "$T/$1-src" && git config user.email t@t.example && git config user.name T )
  python3 -c "import re,sys;p=sys.argv[1];s=open(p).read();open(p,'w').write(re.sub(r'(?m)^sourceDir = .*$', 'sourceDir = \"'+sys.argv[2]+'\"', s, count=1))" "$cfg" "$T/$1-src"
}
rm -rf "$DOTFILES_TRUST_DIR"
mkrepo a; ( cd "$T/a-up" && echo v2 > f && sc -am "Fusion signée par GitHub" && git push -q origin main )
out="$(dotfiles update -y 2>&1)"
check "update : un commit signé par la clé de GitHub passe ; les clés de confiance sont figées au premier passage" \
  '[ "$(cat "$T/a-src/f")" = v2 ]' '[ -s "$DOTFILES_TRUST_DIR/github.gpg" ]' 'has "$out" "appliqué"'
mkrepo b; ( cd "$T/b-up" && echo v2 > f && git commit -qam "Sans signature" && git push -q origin main )
out="$(dotfiles update -y 2>&1)"; rc=$?
check "update refusé : commit non signé, rien n'est modifié" \
  '[ $rc != 0 ]' 'has "$out" "Sans signature"' 'has "$out" "non signé"' 'has "$out" "Mise à jour refusée"' '[ "$(cat "$T/b-src/f")" = v1 ]'
mkrepo c; ( cd "$T/c-up" && echo v2 > f && sc_autre -am "Autre clé gpg" && git push -q origin main )
out="$(dotfiles update -y 2>&1)"; rc=$?
check "update refusé : signature valide mais d'une autre clé que celle de GitHub" \
  '[ $rc != 0 ]' 'has "$out" "Autre clé gpg"' '[ "$(cat "$T/c-src/f")" = v1 ]'
mkrepo d; ( cd "$T/d-up" && echo v2 > f && sc -am "Bon" && echo v3 > f && git commit -qam "Glissé au milieu" && echo v4 > f && sc -am "Bon aussi" && git push -q origin main )
out="$(dotfiles update -y 2>&1)"; rc=$?
check "update refusé : un seul commit non signé dans la série suffit ; seul celui-là est désigné" \
  '[ $rc != 0 ]' 'has "$out" "Glissé au milieu"' '! has "$out" "✗ .* Bon"' '[ "$(cat "$T/d-src/f")" = v1 ]'
mkrepo w; ( cd "$T/w-up" && echo v2 > f && sc_web -am "Modifié dans l'interface web, directement sur main" && git push -q origin main )
out="$(dotfiles update -y 2>&1)"; rc=$?
check "update refusé : signé par la clé de GitHub mais sans pull request fusionnée (modification directe sur main, #189)" \
  '[ $rc != 0 ]' 'has "$out" "aucune pull request fusionnée ne le porte"' '[ "$(cat "$T/w-src/f")" = v1 ]'
mkrepo x; ( cd "$T/x-up" && echo v2 > f && sc -am "Fusion, API muette" && git push -q origin main )
touch "$HOME/.mock-github-down"; out="$(dotfiles update -y 2>&1)"; rc=$?; rm -f "$HOME/.mock-github-down"
check "update refusé quand l'API de GitHub ne répond pas : pas de preuve, pas de mise à jour" \
  '[ $rc != 0 ]' 'has "$out" "API de GitHub n.a pas répondu"' '[ "$(cat "$T/x-src/f")" = v1 ]' \
  'dotfiles update -y >/dev/null 2>&1 && [ "$(cat "$T/x-src/f")" = v2 ]'
mkrepo e; ( cd "$T/e-up" && echo v2 > f && git commit -qam "Pas relu" && git push -q origin main )
out="$(dotfiles update -y --no-verify 2>&1)"
check "update --no-verify : applique quand même, en le disant" \
  '[ "$(cat "$T/e-src/f")" = v2 ]' 'has "$out" "signatures NON vérifiées"'
mkrepo f; ( cd "$T/f-up" && echo v2 > f && sc -am "Nouveauté" && git push -q origin main )
S="$(DOTFILES_BACKGROUND=1 dotfiles status --json)"; bg="$(js ".updates.dotfiles.behind")"
S="$(dotfiles status --json)"
check "en arrière-plan (agent de la barre des menus), aucun git fetch : le dépôt distant n'est interrogé qu'à ta demande" \
  '[ "$bg" = 0 ]' '[ "$(js ".updates.dotfiles.behind")" = 1 ]'
rm -rf "$DOTFILES_TRUST_DIR"; GITHUB_BAK="$DOTFILES_TRUST_GITHUB_FPR"; export DOTFILES_TRUST_GITHUB_FPR=0000000000000000000000000000000000000000
out="$(dotfiles trust init 2>&1)"
check "trust : une clé qui n'a pas l'empreinte épinglée est refusée" \
  'has "$out" "empreinte différente"' '[ ! -e "$DOTFILES_TRUST_DIR/github.gpg" ]'
export DOTFILES_TRUST_GITHUB_FPR="$GITHUB_BAK"
dotfiles trust init --force >/dev/null 2>&1; out="$(dotfiles trust 2>&1)"
check "trust : montre les clés figées, sans clé privée" \
  'has "$out" "clé de GitHub (fusions de pull request) : oui"' 'has "$out" "clés de signature SSH : 0"' '! grep -rq PRIVATE "$DOTFILES_TRUST_DIR"'
# Signatures SSH : seulement avec un vrai ssh-keygen (le faux des tests ne signe ni ne vérifie)
real_ssh="$(PATH="$(printf '%s' "$PATH" | tr ':' '\n' | grep -v "$REPO/tests/mock" | paste -sd: -)"; command -v ssh-keygen 2>/dev/null)"
if [ -n "$real_ssh" ]; then
  mkdir -p "$tk/bin"; ln -sf "$real_ssh" "$tk/bin/ssh-keygen"
  ( PATH="$tk/bin:$PATH"; ssh-keygen -q -t ed25519 -N "" -f "$tk/maint" -C maint; ssh-keygen -q -t ed25519 -N "" -f "$tk/intrus" -C intrus )
  printf 'maint@t.example namespaces="git" %s\n' "$(cut -d' ' -f1,2 "$tk/maint.pub")" > "$tk/signers"
  dotfiles trust init --force >/dev/null 2>&1
  mkrepo s; ( cd "$T/s-up" && echo v2 > f && PATH="$tk/bin:$PATH" git -c gpg.format=ssh -c user.signingkey="$tk/maint" commit -q -S -am "Signé SSH" && git push -q origin main )
  out="$(PATH="$tk/bin:$PATH" dotfiles update -y 2>&1)"
  check "update : un commit signé par une clé SSH de mainteneur passe" '[ "$(cat "$T/s-src/f")" = v2 ]'
  mkrepo i; ( cd "$T/i-up" && echo v2 > f && PATH="$tk/bin:$PATH" git -c gpg.format=ssh -c user.signingkey="$tk/intrus" commit -q -S -am "Clé SSH inconnue" && git push -q origin main )
  out="$(PATH="$tk/bin:$PATH" dotfiles update -y 2>&1)"; rc=$?
  check "update refusé : signature SSH d'une clé qui n'est pas dans les clés de confiance" '[ $rc != 0 ]' '[ "$(cat "$T/i-src/f")" = v1 ]'
else
  echo "  SAUTÉ signatures SSH : pas de vrai ssh-keygen ici"; echo "@@SKIP update : signatures SSH (pas de vrai ssh-keygen)"
fi
cp "$T/cfg.avant-trust" "$cfg"; export DOTFILES_NO_FETCH=1; unset DOTFILES_DIFF_CMD

journey "J'ai installé dotfiles par Homebrew : je mets à jour, je refuse, je reviens en arrière (ADR 0020)"
# Une fausse installation Homebrew : opt/dotfiles relié à Cellar/dotfiles/<version>, copie du dépôt testé sans .git
export MOCK_BREW_PREFIX="$T/brew"; bst="$HOME/.mock-brew"
copie() { mkdir -p "$1" && (cd "$REPO" && tar --exclude=.git --exclude=node_modules --exclude=./tests -cf - .) | (cd "$1" && tar -xf -) && printf 'v%s\n' "$2" > "$1/VERSION"; }
copie "$bst/dotfiles-next" 2026.12.30; echo 2026.12.30 > "$bst/dotfiles-stable"
bopt="$MOCK_BREW_PREFIX/opt/dotfiles/libexec"; cp "$cfg" "$T/cfg.avant-brew"
sdir() { awk -F'"' '/^sourceDir/ { print $2; exit }' "$cfg"; }
clone="$(sdir)"
out="$(printf 'o\nn\n' | DOTFILES_DIFF_CMD="echo ~/.zshrc modifié" dotfiles update --vers-homebrew 2>&1)"
check "update --vers-homebrew : installe la formule et l'épingle, montre l'aperçu ; un refus laisse dotfiles sur mon clone" \
  'has "$out" "brew install datichb/tap/dotfiles"' '[ -f "$bopt/VERSION" ]' '[ -f "$bst/dotfiles-pinned" ]' 'has "$out" "zshrc modifié"' \
  'has "$out" "dotfiles reste sur ton clone"' '[ "$(sdir)" = "$clone" ]'
out="$(dotfiles update --vers-homebrew -y 2>&1)"
check "update --vers-homebrew -y : la config pointe vers la copie de Homebrew, appliquée ; mon clone n'est pas touché" \
  '[ "$(sdir)" = "$bopt" ]' '[ "$(cat "$HOME/.config/dotfiles/version")" = v2026.12.30 ]' 'has "$out" "ne sert plus à dotfiles"' '[ -e "$clone/.git" ]' \
  'has "$(dotfiles update --vers-homebrew 2>&1)" "déjà installé par Homebrew"'
out="$(dotfiles update -y 2>&1)"
check "ensuite : version tirée de VERSION, ni git ni clés de confiance" \
  '[ "$(cat "$HOME/.config/dotfiles/version")" = v2026.12.30 ]' \
  'has "$(dotfiles doctor 2>&1)" "v2026.12.30 (Homebrew)"' 'has "$(dotfiles trust 2>&1)" "vérifiée par son empreinte"' \
  '[ "$(dotfiles update -y 2>&1 | grep -c "Déjà à jour (v2026.12.30)")" = 1 ]'
copie "$bst/dotfiles-next" 2026.12.31; printf '\n## 31/12/2026\n- Une nouveauté de fin d année.\n' >> "$bst/dotfiles-next/NOUVEAUTES.md"; echo 2026.12.31 > "$bst/dotfiles-stable"
check "status sait qu'une nouvelle version attend dans le tap" '[ "$(dotfiles status --json | jq ".updates.dotfiles.behind")" = 1 ]'
printf 'dotfiles\nwget\n' > "$bst/outdated"; echo request > "$bst/formula/dotfiles"
check "la formule dotfiles n'est pas un outil : ni dans les mises à jour Homebrew, ni hors catalogue ; ajout, retrait, adoption et brew upgrade refusés" \
  '[ "$(dotfiles status --json | jq -c ".updates.brew")" = "[\"wget\"]" ]' '! dotfiles status --json | jq -e ".packages.undeclared[] | select(.name == \"dotfiles\")" >/dev/null' \
  'o="$(dotfiles app add dotfiles 2>&1)"; [ $? != 0 ] && has "$o" "se met à jour lui-même"' '! dotfiles app remove dotfiles >/dev/null 2>&1' \
  '! dotfiles app adopt dotfiles >/dev/null 2>&1' 'o="$(dotfiles upgrade dotfiles 2>&1)"; [ $? != 0 ] && has "$o" "dotfiles update"' \
  '! brew upgrade dotfiles 2>/dev/null' '[ -d "$bst/dotfiles-next" ]'
rm -f "$bst/outdated" "$bst/formula/dotfiles"
out="$(printf 'n\n' | dotfiles update 2>&1)"
check "nouvelle version : on me demande avant brew upgrade, et un non ne change rien" \
  'has "$out" "Nouvelle version : v2026.12.30 → v2026.12.31"' 'has "$out" "Rien n.est changé"' '! grep -qx dotfiles "$bst/upgrades" 2>/dev/null' '[ -d "$bst/dotfiles-next" ]'
out="$(printf 'o\nn\n' | DOTFILES_DIFF_CMD="echo ~/.zshrc modifié" dotfiles update 2>&1)"
check "installée, mais l'aperçu refusé : ce Mac garde l'ancienne version en attendant, rien d'autre ne l'appliquera (régression du git reset)" \
  'has "$out" "dotfiles v2026.12.31 installé par Homebrew"' '[ -f "$bst/dotfiles-pinned" ]' 'has "$out" "· Une nouveauté de fin d année."' 'has "$out" "zshrc modifié"' \
  'has "$out" "ce Mac garde v2026.12.30 en attendant"' '[ "$(sdir)" = "$HOME/.local/state/dotfiles/precedente" ]' \
  '[ "$(cat "$HOME/.config/dotfiles/version")" = v2026.12.30 ]' '[ "$(cat "$bopt/VERSION")" = v2026.12.31 ]'
out="$(dotfiles update -y 2>&1)"
check "update suivant : Homebrew reprend la main et la nouvelle version s'applique" \
  'has "$out" "dotfiles v2026.12.31 installé par Homebrew, pas encore appliqué"' '[ "$(sdir)" = "$bopt" ]' '[ "$(cat "$HOME/.config/dotfiles/version")" = v2026.12.31 ]'
out="$(dotfiles update --revenir -y 2>&1)"
check "update --revenir : la version gardée est réappliquée, les mises à jour suspendues, et je sais ce que je perds" \
  'has "$out" "v2026.12.31 → v2026.12.30"' 'has "$out" "· Une nouveauté de fin d année."' '[ "$(cat "$HOME/.config/dotfiles/version")" = v2026.12.30 ]' \
  '[ "$(sdir)" = "$HOME/.local/state/dotfiles/precedente" ]' '[ -f "$HOME/.local/state/dotfiles/update-suspendu" ]' \
  'has "$(dotfiles update --revenir -y 2>&1)" "déjà sur la version précédente"'
out="$(dotfiles update -y 2>&1)"
check "après un retour : le update suivant réapplique la version de Homebrew" '[ "$(cat "$HOME/.config/dotfiles/version")" = v2026.12.31 ]' '[ ! -f "$HOME/.local/state/dotfiles/update-suspendu" ]'
cp "$T/cfg.avant-brew" "$cfg"; unset MOCK_BREW_PREFIX; rm -f "$bst/dotfiles-stable"; dotfiles update -y >/dev/null 2>&1 || true

journey "Une version publiée : la formule Homebrew du tap pointe vers son archive, empreinte comprise (ADR 0020)"
fdir="$T/formule"; mkdir -p "$fdir"; git -C "$REPO" archive --prefix=dotfiles-publication-x/ HEAD | gzip > "$fdir/a.tar.gz"
fsum="$( (shasum -a 256 "$fdir/a.tar.gz" 2>/dev/null || sha256sum "$fdir/a.tar.gz") | cut -d" " -f1)"
r1="$(bash "$REPO/.github/scripts/formule-tap.sh" v2026.12.30 exemple/dotfiles-publication "$fdir/tap" "$fdir/a.tar.gz")"
r2="$(bash "$REPO/.github/scripts/formule-tap.sh" v2026.12.30 exemple/dotfiles-publication "$fdir/tap" "$fdir/a.tar.gz")"
fr="$(cat "$fdir/tap/Formula/dotfiles.rb")"
check "Formula/dotfiles.rb : archive de l'étiquette, son empreinte, chezmoi et git ; réécrite seulement si elle change" \
  '[ "$r1" = changée ] && [ "$r2" = inchangée ]' \
  'has "$fr" "url \"https://github.com/exemple/dotfiles-publication/archive/refs/tags/v2026.12.30.tar.gz\""' \
  'has "$fr" "sha256 \"$fsum\""' 'has "$fr" "homepage \"https://$(cat "$REPO/CNAME")/\""' 'has "$fr" "depends_on \"chezmoi\""' 'has "$fr" "#{opt_libexec}/install.sh"' \
  '! command -v ruby >/dev/null || ruby -c "$fdir/tap/Formula/dotfiles.rb" >/dev/null'
check "une version mal formée est refusée, la formule ne change pas" \
  '! bash "$REPO/.github/scripts/formule-tap.sh" 2026-12-31 exemple/dotfiles-publication "$fdir/tap" "$fdir/a.tar.gz" 2>/dev/null' \
  '[ "$(cat "$fdir/tap/Formula/dotfiles.rb")" = "$fr" ]'

# L'outil de publication reste dans l'atelier (ADR 0019) : le dépôt public n'a pas publication/, ce parcours n'y a
# pas d'objet. Ce n'est pas un saut faute d'outil sur la machine : rien n'est annoncé.
if [ -f "$REPO/publication/publier.sh" ]; then
journey "Je publie une version dans le dépôt public : un instantané, sans les recherches ni l'outil (ADR 0019)"
pub="$T/publication.git"; pubc="$T/publication"; at="$T/atelier-pub"; v="v$(date +%Y.%m.%d)"
git init -q --bare -b main "$pub"; git clone -q "$pub" "$pubc" 2>/dev/null
git clone -q "$REPO" "$at" 2>/dev/null; git -C "$at" update-ref refs/remotes/origin/main HEAD
publier() { PUBLIER_SOURCE="$at" PUBLIER_AUTEUR="Mainteneur <1+m@users.noreply.github.com>" bash "$REPO/publication/publier.sh" "$@" "$pubc" 2>&1; }
out="$(publier --essai)"
check "--essai : commit prêt dans le clone, rien d'envoyé" \
  'has "$out" "$v prête"' '[ "$(git -C "$pubc" show HEAD:VERSION)" = "$v" ]' '! git --git-dir="$pub" rev-parse -q --verify main >/dev/null'
rm -rf "$pubc"; git clone -q "$pub" "$pubc" 2>/dev/null   # l'essai n'a rien envoyé : on repart d'un clone neuf
out="$(publier)"; t="$(git --git-dir="$pub" ls-tree -r --name-only main)"
check "publiée : un commit, sans docs/recherche/ ni publication/, numéro dans VERSION ; pas d'étiquette, la release attend la CI" \
  'has "$out" "dotfiles $v publiée"' '[ "$(git --git-dir="$pub" rev-list --count main)" = 1 ] && [ -z "$(git --git-dir="$pub" for-each-ref refs/tags)" ]' \
  'printf "%s\n" "$t" | grep -qx .github/workflows/version.yml' \
  '! printf "%s\n" "$t" | grep -qE "^(docs/recherche|publication)/"' 'printf "%s\n" "$t" | grep -qx ".github/workflows/ci.yml" && printf "%s\n" "$t" | grep -qx LICENSE && printf "%s\n" "$t" | grep -qx _config.yml' \
  '[ "$(git --git-dir="$pub" show main:VERSION)" = "$v" ]' '[ "$(git --git-dir="$pub" log -1 --format="%ae %ce" main)" = "1+m@users.noreply.github.com 1+m@users.noreply.github.com" ]'
check "les liens vers les recherches deviennent du texte ; la ligne du README qui n'existait que pour elles disparaît" \
  '! git --git-dir="$pub" grep -qE "\]\([^)]*recherche/" main -- "*.md"' '! git --git-dir="$pub" show main:README.md | grep -q "docs/recherche"' \
  'git --git-dir="$pub" show main:docs/securite.md | grep -q "clé n.est dans aucun environnement"'
out="$(publier)"
check "rien de nouveau depuis la dernière publication : refusé" 'has "$out" "Rien de nouveau"' '[ "$(git --git-dir="$pub" rev-list --count main)" = 1 ]'
echo "- Une nouveauté." >> "$at/NOUVEAUTES.md"; git -C "$at" -c user.name=t -c user.email=t@t.example commit -qam n; git -C "$at" update-ref refs/remotes/origin/main HEAD
out="$(publier)"
check "deuxième publication le même jour : .2, un commit de plus" \
  'has "$out" "dotfiles $v.2 publiée"' '[ "$(git --git-dir="$pub" rev-list --count main)" = 2 ]' '[ "$(git --git-dir="$pub" show main:VERSION)" = "$v.2" ]'
echo "Le serveur perso s'appelle zorglub." >> "$at/README.md"; git -C "$at" -c user.name=t -c user.email=t@t.example commit -qam z; git -C "$at" update-ref refs/remotes/origin/main HEAD
printf '# essai\nzorglub\n' > "$T/interdits"; out="$(PUBLIER_INTERDITS="$T/interdits" publier)"
check "un motif interdit dans l'instantané (rien de personnel ni d'interne) : rien n'est publié, et le fichier fautif est nommé" \
  'has "$out" "Motif interdit"' 'has "$out" "README.md"' '[ "$(git --git-dir="$pub" rev-list --count main)" = 2 ]'
git -C "$pubc" reset -q --hard; git -C "$pubc" clean -qfd
echo "- Encore." >> "$at/NOUVEAUTES.md"; git -C "$at" -c user.name=t -c user.email=t@t.example commit -qam e; git -C "$at" update-ref refs/remotes/origin/main HEAD
git -C "$pubc" config user.name "Moi"; git -C "$pubc" config user.email "moi@compte.example"
out="$(PUBLIER_SOURCE="$at" bash "$REPO/publication/publier.sh" "$pubc" 2>&1)"
check "sans PUBLIER_AUTEUR : identité git du clone public ; numéro .3, même sans étiquette (les versions de l'historique comptent, régression)" \
  'has "$out" "publiée"' '[ "$(git --git-dir="$pub" log -1 --format="%an <%ae> | %cn <%ce>" main)" = "Moi <moi@compte.example> | Moi <moi@compte.example>" ]' \
  '[ "$(git --git-dir="$pub" show main:VERSION)" = "$v.3" ]'
printf "x\n" > "$pubc/modif"; out="$(publier)"
check "un clone public avec des changements non commités : rien n'est publié" 'has "$out" "changements non commités"' '[ "$(git --git-dir="$pub" rev-list --count main)" = 3 ]'
rm -f "$pubc/modif"
fi

}
