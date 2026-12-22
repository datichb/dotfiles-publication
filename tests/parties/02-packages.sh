# shellcheck shell=bash
# Partie « packages » de tests/run.sh : paquets, état, nettoyage, export et réimport.
# Chargée par run.sh, qui fournit check, journey, new_mac et les autres fonctions communes (ADR 0008).

part_packages() {
  # Le Mac de « packages » : ses comptes, ses outils IA et la signature de commits, comme à la fin des parcours de config
  new_mac
  printf 'gitlab\ngitlab.entreprise.example\njdupont\n\nJean Dupont\n  jean.dupont@entreprise.example \r\nglpat-AAA\nglpat-AAA\n2027-03-01\n' | dotfiles account add >/dev/null 2>&1
  printf 'github\n\njdupont-dev\ngithub-perso\n\njean@perso.example\nghp_PERSO\nghp_PERSO\n2027-01-15\n' | dotfiles account add >/dev/null 2>&1
  printf 'github\n\nautre-login\ngithub-asso\n\njean@asso.example\nghp_ASSO\nghp_ASSO\n\n' | dotfiles account add >/dev/null 2>&1
  printf 'bedrock\neu-west-3\nABSKbedrock+key/1=\nABSKbedrock+key/1=\n%s\n' "$(date_plus 5)" | dotfiles account add --type bedrock >/dev/null 2>&1
  mkdir -p "$HOME/.claude"; echo '{"theme":"dark"}' > "$HOME/.claude/settings.json"
  printf 'n\n\n\n' | dotfiles tool add claude-code >/dev/null 2>&1
  printf 'n\neu-west-1\nmon-modele-v1\n' | dotfiles tool add opencode >/dev/null 2>&1
  dotfiles sign on github-perso >/dev/null 2>&1
  chezmoi apply >/dev/null

journey "J'installe et je retire des outils"
brew install git jq >/dev/null   # une partie du socle déjà là
dotfiles app add ffmpeg >/dev/null 2>&1
check "app add installe avec les dépendances et déclare l'outil" \
  'brew list --versions ffmpeg && brew list --versions lame && brew list --versions x264' \
  '[ "$(apps_in_cfg)" = "brew:ffmpeg" ]' 'grep -q "^brew \"ffmpeg\"" "$bf" && grep -q "^brew \"chezmoi\"" "$bf"'
check "app add refuse doublon, socle, inconnu et nom invalide, sans rien déclarer" \
  '! dotfiles app add ffmpeg >/dev/null 2>&1' '! dotfiles app add jq >/dev/null 2>&1' \
  '! dotfiles app add nexistepas >/dev/null 2>&1' '! dotfiles app add "x\"; rm" >/dev/null 2>&1' \
  '[ "$(apps_in_cfg)" = "brew:ffmpeg" ]'
dotfiles app add firefox >/dev/null 2>&1
printf 'a\n' | dotfiles app add docker >/dev/null 2>&1
dotfiles app add sox --formula >/dev/null 2>&1
dotfiles app add tap/perso/outil >/dev/null 2>&1
check "app add reconnaît app, formule d'un tap, et demande si les deux existent" \
  'apps_in_cfg | grep -q "cask:firefox" && grep -q "^cask \"firefox\"" "$bf"' \
  'apps_in_cfg | grep -q "cask:docker" && brew list --cask --versions docker && ! brew list --versions docker' \
  'apps_in_cfg | grep -q "brew:tap/perso/outil" && grep -q "^brew \"tap/perso/outil\"" "$bf"'
out="$(printf 'o\n' | MOCK_APPLY_ASKS=1 MOCK_STATUS=$'MM .local/bin/exemple\n M .config/autre' dotfiles app add wget 2>&1)"; rc=$?
check "app add : si chezmoi pose une question, rien n'attend (échec tout de suite, même avec une réponse tapée) et la cause est dite" \
  '[ $rc != 0 ]' 'has "$out" "chezmoi apply a échoué"' 'has "$out" "hors de chezmoi.*\.local/bin/exemple"' \
  '! printf "%s" "$out" | grep -q "\.config/autre"' 'has "$out" "wget est installé et au catalogue"' \
  'tail -1 "$HOME/.mock-chezmoi-apply" | grep -q -- "--no-tty"'
dotfiles app remove wget >/dev/null 2>&1
out="$(printf '\n' | dotfiles app remove ffmpeg 2>&1)"   # Entrée : retirer (choix par défaut)
check "app remove désinstalle et ne retire que les dépendances devenues orphelines" \
  '! brew list --versions ffmpeg && ! apps_in_cfg | grep -q ffmpeg && ! grep -q ffmpeg "$bf"' \
  '! brew list --versions x264 && brew list --versions lame' \
  'has "$out" "ne servent plus à rien" && has "$out" "x264 retiré"'
dotfiles app adopt lame >/dev/null 2>&1   # lame demandé à la main ET dépendance de sox
out="$(printf 'n\n' | dotfiles app remove lame 2>&1)"
check "app remove : un outil encore requis reste installé mais sort du catalogue" \
  'brew list --versions lame && ! apps_in_cfg | grep -q lame && has "$out" sox'
check "app remove refuse le socle et ce qui n'est pas au catalogue ; gère les apps" \
  '! dotfiles app remove jq >/dev/null 2>&1 && brew list --versions jq' \
  '! dotfiles app remove ripgrep >/dev/null 2>&1' \
  'printf "o\n" | dotfiles app remove docker >/dev/null 2>&1' '! brew list --cask --versions docker && ! apps_in_cfg | grep -q docker'

journey "Je rattrape ce que j'ai installé à la main"
brew install wget htop >/dev/null
lst="$(dotfiles app list 2>&1)"
check "app list montre catalogue, socle, absents et outils hors catalogue" \
  'has "$lst" "^    ✓ firefox  *app$"' 'has "$lst" "^    ✓ tap/perso/outil  *formule$"' \
  'has "$lst" "^  Socle  15 outils" && has "$lst" "git · jq"' 'has "$lst" "^    ✗ starship  *absent$"' \
  'has "$lst" "⚠ 2 outils installés hors catalogue"'
check "app adopt : un par un, ou par nom sans réinstaller ; refuse un outil absent" \
  'printf "n\no\nn\n" | dotfiles app adopt >/dev/null 2>&1' '[ "$(apps_in_cfg | tr " " "\n" | grep -c "brew:htop\|brew:wget")" = 1 ]' \
  'dotfiles app adopt wget >/dev/null 2>&1' '! dotfiles app adopt htop >/dev/null 2>&1' \
  'apps_in_cfg | grep -q "brew:wget" && apps_in_cfg | grep -q "brew:htop"' \
  '! dotfiles app adopt ripgrep >/dev/null 2>&1' \
  'dotfiles app adopt 2>&1 | grep -q "Tout ce qui est installé est déclaré"'

journey "Je réinstalle tout sur un Mac vierge"
rm -rf "$HOME/.mock-brew"
dotfiles app sync >/dev/null 2>&1
check "app sync réinstalle le socle et tout le catalogue" \
  'brew list --versions starship && brew list --versions sox && brew list --cask --versions firefox && brew list --versions tap/perso/outil'

journey "J'installe des CLI npm, Python et Rust (via mise)"
ma="$HOME/.config/mise/conf.d/50-apps.toml"
out="$(dotfiles app add npm:prettier 2>&1)"
dotfiles app add black --pipx >/dev/null 2>&1
dotfiles app add tokei --cargo >/dev/null 2>&1
dotfiles app add npm:@biomejs/biome >/dev/null 2>&1
check "app add npm:/--pipx/--cargo : déclaré, écrit pour mise et installé" \
  'py "assert [a for a in d[\"data\"][\"apps\"] if a[\"source\"] in (\"npm\",\"pypi\",\"cargo\")] == [{\"name\":\"prettier\",\"source\":\"npm\"},{\"name\":\"black\",\"source\":\"pypi\"},{\"name\":\"tokei\",\"source\":\"cargo\"},{\"name\":\"@biomejs/biome\",\"source\":\"npm\"}]"' \
  'python3 -c "import tomllib,sys;t=tomllib.load(open(sys.argv[1],\"rb\"))[\"tools\"];assert t=={\"npm:prettier\":\"latest\",\"pypi:black\":\"latest\",\"cargo:tokei\":\"latest\",\"npm:@biomejs/biome\":\"latest\"},t" "$ma"' \
  '[ "$(sort "$HOME/.mock-mise/installed" | tr "\n" " ")" = "cargo:tokei npm:@biomejs/biome npm:prettier pypi:black " ]' \
  '! grep -q prettier "$bf"'
check "prérequis manquant signalé (Node pour les CLI npm)" 'has "$out" "dotfiles runtime add node"'
check "nom invalide ou paquet inconnu : refusé, rien de déclaré" \
  '! dotfiles app add "npm:Pas Bon" >/dev/null 2>&1' '! dotfiles app add npm:nexistepas >/dev/null 2>&1' \
  '! py "assert any(a[\"name\"]==\"nexistepas\" for a in d[\"data\"][\"apps\"])" 2>/dev/null' '! grep -q nexistepas "$ma"'
lst="$(dotfiles app list 2>&1)"
check "app list montre leur type et leur état" \
  'has "$lst" "^    ✓ prettier  *npm$"' 'has "$lst" "^    ✓ black  *pypi$"' 'has "$lst" "^    ✓ @biomejs/biome  *npm$"'
npm install -g cowsay; mise install npm:typescript
st() { S="$(dotfiles status --json "$@")"; }; js() { printf '%s' "$S" | jq -r "$1"; }; st
check "un npm -g ou un CLI mise installés à la main sont signalés" \
  '[ "$(js "[.packages.undeclared[]|.source+\":\"+.name]|sort|join(\",\")")" = "npm:typescript,npmg:cowsay" ]' \
  'dotfiles status | grep -q "cowsay (npm -g)"'
npm install -g @acme/outil; st
check "un npm -g à portée (@portée/nom) est signalé, et status ne laisse aucun dossier temporaire" \
  '[ "$(js "[.packages.undeclared[]|select(.source==\"npmg\")|.name]|sort|join(\",\")")" = "@acme/outil,cowsay" ]' \
  'mkdir -p "$T/tmpstatus"; TMPDIR="$T/tmpstatus" dotfiles status --json >/dev/null 2>&1; ! ls -d "$T"/tmpstatus/dotfiles-status.* >/dev/null 2>&1'
npm uninstall -g @acme/outil
printf 's\na\n' | dotfiles clean >/dev/null 2>&1   # typescript : supprimer · cowsay : adopter
check "clean : un npm -g adopté passe sous mise ; un CLI mise supprimé est désinstallé" \
  'apps_in_cfg | grep -q "npm:cowsay" && grep -qxF npm:cowsay "$HOME/.mock-mise/installed" && ! grep -qx cowsay "$HOME/.mock-npm-global"' \
  '! grep -qxF npm:typescript "$HOME/.mock-mise/installed"'
dotfiles app remove prettier >/dev/null 2>&1
check "app remove désinstalle via mise et retire de la config mise" \
  '! grep -qxF npm:prettier "$HOME/.mock-mise/installed" && ! grep -q prettier "$ma" && ! apps_in_cfg | grep -q prettier'
: > "$HOME/.mock-mise/installed"
dotfiles app sync >/dev/null 2>&1
check "app sync réinstalle aussi les CLI mise" \
  '[ "$(sort "$HOME/.mock-mise/installed" | tr "\n" " ")" = "cargo:tokei npm:@biomejs/biome npm:cowsay pypi:black " ]'

journey "Mon Mac dérive : dotfiles status le voit"
st
check "Mac conforme : rien de manquant ni hors catalogue" '[ "$(js "[.packages.missing, .packages.undeclared]|map(length)|add")" = 0 ]'
brew install ripgrep >/dev/null; brew uninstall starship >/dev/null
brew install ffmpeg >/dev/null; brew uninstall ffmpeg >/dev/null   # laisse x264 orpheline
printf '1.5GB\n' > "$HOME/.mock-brew/cleanup"; printf 'gh\nfirefox\n' > "$HOME/.mock-brew/outdated"
mkdir -p "$HOME/.npm/_cacache"; head -c 3000000 /dev/zero > "$HOME/.npm/_cacache/blob"
st
check "dérive détectée : absent du socle, hors catalogue, orpheline" \
  '[ "$(js "[.packages.missing[]|.name+\":\"+.origin]|join(\",\")")" = "starship:socle" ]' \
  '[ "$(js "[.packages.undeclared[].name]|join(\",\")")" = ripgrep ]' '[ "$(js ".packages.orphans|join(\",\")")" = x264 ]'
check "espace récupérable et mises à jour mesurés" \
  '[ "$(js .space.brew_cleanup_kb)" = 1572864 ]' \
  '[ "$(js ".space.caches[0].name")" = npm ] && [ "$(js ".space.caches[0].kb")" -ge 2900 ]' \
  '[ "$(js ".updates.brew|join(\",\")")" = "gh,firefox" ]'
check "verdict : à regarder (jeton qui expire), à traiter (jeton expiré)" \
  '[ "$(js "[.tokens[]|select(.state==\"soon\").name]|join(\",\")")" = bedrock ] && [ "$(js .level)" = warn ]' \
  'printf "vieux\t2020-01-01\t2020-01-01\n" >> "$HOME/.local/state/dotfiles/expiry.tsv"; st' '[ "$(js .level)" = alert ]'
brew install starship >/dev/null
check "--cached réutilise le dernier calcul, --max-age 0 recalcule" \
  'st --cached; [ "$(js ".packages.missing|length")" = 1 ]' \
  'st --cached --max-age 0; [ "$(js ".packages.missing|length")" = 0 ]' \
  '! dotfiles status --nope >/dev/null 2>&1'
brew uninstall starship >/dev/null; out="$(dotfiles status 2>&1)"
check "rendu lisible : sections, sévérité, délais, tailles en français" \
  'has "$out" "1 outil déclaré absent"' 'has "$out" "^      starship  *socle$"' \
  'has "$out" "✗ vieux  *expiré depuis"' 'has "$out" "1,5 Go"'
check "status et doctor : même verdict compté, chacun renvoie à l'autre, plus de doublon (expirations, mises à jour)" \
  'has "$out" "^  ✗ 1 point à traiter, [0-9]* autres\? à regarder$"' 'has "$out" "pour vérifier dotfiles lui-même .*: dotfiles doctor"' \
  'd="$(dotfiles doctor 2>&1)"; has "$d" "pour l’état de ce Mac .*: dotfiles status" && ! has "$d" "Expirations" && ! has "$d" "Outils à jour"' \
  'has "$(dotfiles doctor 2>&1)" "^  ⚠ [0-9]* points\? à regarder$\|^  ✓ Rien à faire$"'
esc="$(printf '\033')"
check "couleurs : seulement vers un terminal, forçables, coupées par NO_COLOR ; pas d'espaces en fin de ligne" \
  '! has "$out" "$esc"' 'DOTFILES_COLOR=always dotfiles status --cached | grep -q "$esc\[3[12]m"' \
  '! NO_COLOR=1 DOTFILES_COLOR=always dotfiles status --cached | grep -q "$esc"' \
  '! dotfiles status --cached | grep -q " $" && ! dotfiles app list | grep -q " $"'
awk -F'\t' '$1 != "vieux"' "$HOME/.local/state/dotfiles/expiry.tsv" > "$T/e" && mv "$T/e" "$HOME/.local/state/dotfiles/expiry.tsv"

journey "Je fais le ménage avec dotfiles clean"
brew install docker >/dev/null; brew install --cask swiftbar >/dev/null
brew install ffmpeg >/dev/null; brew uninstall ffmpeg >/dev/null
printf '800MB\n' > "$HOME/.mock-brew/cleanup"
mkdir -p "$HOME/.cargo/registry/cache/index"; head -c 2000000 /dev/zero > "$HOME/.cargo/registry/cache/index/crate"
cfg_before="$(cat "$cfg")"
dry="$(dotfiles clean --dry-run 2>&1 </dev/null)"
check "--dry-run montre tout sans rien demander ni modifier" \
  'has "$dry" "^    docker formule$" && has "$dry" "^    swiftbar app$" && has "$dry" x264' \
  'brew list --versions docker && brew list --versions x264 && [ -f "$HOME/.mock-brew/cleanup" ] && [ "$(cat "$cfg")" = "$cfg_before" ]'
# docker : supprimer · ripgrep : ignorer · swiftbar : adopter · orpheline x264 : retirer
# Homebrew : oui · npm : non · cargo : oui · absents (starship) : installer
out="$(printf 's\ni\na\nr\no\nn\no\no\n' | dotfiles clean 2>&1)"; st --cached
check "chaque choix est appliqué : supprimer, ignorer, adopter" \
  '! brew list --versions docker' \
  'py "assert {\"name\":\"ripgrep\",\"source\":\"brew\"} in d[\"data\"][\"ignored\"]" && brew list --versions ripgrep' \
  'apps_in_cfg | grep -q "cask:swiftbar" && grep -q "^cask \"swiftbar\"" "$bf"' \
  '[ "$(js ".packages.undeclared|length")" = 0 ] && [ "$(js .packages.ignored)" = 1 ]'
check "orphelines, Homebrew et caches acceptés nettoyés ; cache refusé gardé ; absents réinstallés" \
  '! brew list --versions x264' '[ ! -f "$HOME/.mock-brew/cleanup" ]' '[ -f "$HOME/.npm/_cacache/blob" ]' \
  '[ -d "$HOME/.cargo/registry/cache" ] && [ -z "$(ls -A "$HOME/.cargo/registry/cache")" ]' \
  'brew list --versions starship' \
  'has "$out" "2 supprimés · 1 adopté · 1 ignoré · 80[0-9] Mo libérés"'
out="$(printf '\n' | dotfiles clean 2>&1)"
check "un 2e passage ne propose que ce qui reste" \
  'has "$out" "Cache npm vidé" && has "$out" "0 supprimé · 0 adopté · 0 ignoré"'
check "app ignore / unignore à la main, avec garde-fous" \
  'dotfiles app unignore ripgrep >/dev/null 2>&1; st' '[ "$(js "[.packages.undeclared[].name]|join(\",\")")" = ripgrep ]' \
  '! dotfiles app unignore ripgrep >/dev/null 2>&1' \
  'dotfiles app ignore ripgrep >/dev/null 2>&1; st' '[ "$(js ".packages.undeclared|length")" = 0 ]' \
  '! dotfiles app ignore ripgrep >/dev/null 2>&1' '! dotfiles app ignore sox >/dev/null 2>&1' \
  '! dotfiles clean --force >/dev/null 2>&1'
dry="$(dotfiles clean --dry-run 2>&1 </dev/null)"
check "Mac propre : clean --dry-run le dit, sans espaces en fin de ligne" \
  'has "$dry" "✓ Rien à nettoyer"' 'has "$dry" "^    ✓ Rien d’installé hors catalogue$"' '! has "$dry" " $"'

journey "Je déclare mes réglages macOS (dotfiles pref, #217)"
pd="$HOME/.mock-defaults"
check "pref add applique avec defaults et déclare ; un réglage ou une valeur inconnus sont refusés" \
  'dotfiles pref add dock.masquer oui >/dev/null 2>&1 && [ "$(cat "$pd/com.apple.dock.autohide")" = true ]' \
  'dotfiles pref add captures.dossier "~/Captures" >/dev/null 2>&1 && grep -q "^\"captures.dossier\" = \"~/Captures\"$" "$cfg"' \
  'py "assert d[\"data\"][\"prefs\"] == {\"dock.masquer\": \"true\", \"captures.dossier\": \"~/Captures\"}"' \
  '! dotfiles pref add dock.inconnu oui >/dev/null 2>&1 && ! dotfiles pref add dock.taille grand >/dev/null 2>&1' \
  'dotfiles pref add dock.masquer oui >/dev/null 2>&1 && [ "$(grep -c "dock.masquer" "$cfg")" = 1 ]'
echo false > "$pd/com.apple.dock.autohide"; st
check "un réglage changé à la main : status le voit (écart, niveau), la liste le marque" \
  '[ "$(js ".prefs.drift | map(.name + \"=\" + .want + \"/\" + .have) | join(\",\")")" = "dock.masquer=true/false" ]' \
  '[ "$(js .level)" != ok ] && [ "$(js .prefs.declared)" = 2 ]' \
  'dotfiles pref list | grep -q "⚠ dock.masquer  *true  *false"'
printf 'r\n' | dotfiles clean >/dev/null 2>&1
check "clean : remettre la valeur voulue, ou adopter l'actuelle" \
  '[ "$(cat "$pd/com.apple.dock.autohide")" = true ]' \
  'echo false > "$pd/com.apple.dock.autohide"; printf "a\n" | dotfiles clean >/dev/null 2>&1; py "assert d[\"data\"][\"prefs\"][\"dock.masquer\"] == \"false\""' \
  '[ "$(dotfiles status --json | jq ".prefs.drift | length")" = 0 ]'
check "pref remove : plus déclaré, la valeur reste sur le Mac ; l'export emporte les réglages déclarés" \
  'dotfiles pref remove dock.masquer >/dev/null 2>&1 && ! grep -q "dock.masquer" "$cfg" && [ "$(cat "$pd/com.apple.dock.autohide")" = false ]' \
  'dotfiles export "$T/prefs-export.toml" >/dev/null 2>&1 && grep -q "^\[data.prefs\]" "$T/prefs-export.toml" && grep -q "captures.dossier" "$T/prefs-export.toml"'
dotfiles pref remove captures.dossier >/dev/null 2>&1
echo Dark > "$pd/-g.AppleInterfaceStyle"; : > "$HOME/.mock-open.log"
check "habillage du Terminal : profils de la charte importés, auto suit l'apparence de macOS, l'écart se voit et se corrige (#236)" \
  'dotfiles pref add terminal.habillage auto >/dev/null 2>&1 && [ "$(cat "$pd/com.apple.Terminal.Default Window Settings")" = "dotfiles sombre" ]' \
  '[ "$(grep -c "\.terminal$" "$HOME/.mock-open.log")" = 2 ] && python3 -c "import plistlib,sys;p=plistlib.load(open(sys.argv[1],\"rb\"));c=plistlib.loads(p[\"ANSIBlueColor\"]);assert p[\"name\"]==\"dotfiles clair\" and c[\"\$objects\"][1][\"NSRGB\"].startswith(b\"0.121569 0.352941 0.619608\")" "$HOME/.config/dotfiles/terminal/dotfiles clair.terminal"' \
  'rm -f "$pd/-g.AppleInterfaceStyle"; [ "$(dotfiles status --json | jq -r ".prefs.drift[0].name + \"=\" + .prefs.drift[0].have")" = "terminal.habillage=sombre" ]' \
  'dotfiles pref sync >/dev/null 2>&1 && [ "$(cat "$pd/com.apple.Terminal.Startup Window Settings")" = "dotfiles clair" ]' \
  'dotfiles pref add terminal.habillage non >/dev/null 2>&1 && [ "$(cat "$pd/com.apple.Terminal.Default Window Settings")" = Basic ] && dotfiles pref remove terminal.habillage >/dev/null 2>&1'

journey "Je retrouve les restes d'apps désinstallées (dotfiles clean)"
mac="$T/mac-fictif"; apps="$mac/apps"; lb="$mac/Library"; rm -rf "$mac"
mkdir -p "$apps/Actif.app/Contents" "$lb/Application Support/Slack" "$lb/Application Support/com.actif.outil.helper" "$lb/Caches/com.vieux.app/c" "$lb/Caches/com.actif.outil" \
  "$lb/Preferences" "$lb/Containers/com.apple.Safari" "$lb/LaunchAgents"
mkplist() { python3 -c 'import plistlib,sys;plistlib.dump(eval(sys.argv[1]),open(sys.argv[2],"wb"))' "$1" "$2"; }
mkplist '{"CFBundleIdentifier": "com.actif.outil"}' "$apps/Actif.app/Contents/Info.plist"
mkplist '{"Label": "x"}' "$lb/Preferences/com.vieux.app.plist"; mkplist '{"Label": "x"}' "$lb/Preferences/com.apple.finder.plist"
mkplist '{"Label": "com.vieux.agent", "ProgramArguments": ["/nulle/part/vieux-agent"]}' "$lb/LaunchAgents/com.vieux.agent.plist"
mkplist '{"Label": "com.actif.agent", "ProgramArguments": ["/bin/sh"]}' "$lb/LaunchAgents/com.actif.agent.plist"
mkplist '{"Label": "homebrew.mxcl.db", "ProgramArguments": ["/nulle/part/db"]}' "$lb/LaunchAgents/homebrew.mxcl.db.plist"
mkdir -p "$apps/Actif.app/Contents/MacOS"; : > "$apps/Actif.app/Contents/MacOS/aide"
mkplist '{"Label": "io.dotfiles.status", "ProgramArguments": ["/bin/sh"]}' "$lb/LaunchAgents/io.dotfiles.status.plist"
mkplist '{"Label": "com.inconnu.truc", "ProgramArguments": ["/bin/sh", "-c", "x"]}' "$lb/LaunchAgents/com.inconnu.truc.plist"
mkplist "{\"Label\": \"com.autre.aide\", \"Program\": \"$apps/Actif.app/Contents/MacOS/aide\"}" "$lb/LaunchAgents/com.autre.aide.plist"
echo cache > "$lb/Caches/com.vieux.app/c/f"; : > "$HOME/.mock-launchctl.log"
export DOTFILES_LIBRARY="$lb" DOTFILES_APP_DIRS="$apps"
S="$(dotfiles status --json)"; ign0="$(js ".packages.ignored")"
check "status : seuls les dossiers et agents sans app installée sont signalés (apps, Apple, Homebrew, noms libres écartés)" \
  '[ "$(js "[.residues[].id]|sort|join(\",\")")" = "com.vieux.agent,com.vieux.app,com.vieux.app" ]' \
  '[ "$(js "[.residues[]|select(.kind==\"Caches\")]|length")" = 1 ]'
check "status : ce qui démarre avec la session, chaque agent rattaché à son app, à Homebrew ou à dotfiles ; orphelins et inconnus à part (#218)" \
  '[ "$(js "[.startup[]|.label+\"=\"+.kind+\":\"+.owner]|sort|join(\",\")")" = "com.actif.agent=app:Actif,com.autre.aide=app:Actif,com.inconnu.truc=inconnu:,com.vieux.agent=orphelin:,homebrew.mxcl.db=homebrew:db,io.dotfiles.status=dotfiles:dotfiles" ]'
out="$(dotfiles status 2>&1)"
check "status : la rubrique Restes d'apps nomme les restes et renvoie à clean ; la rubrique démarrage résume et nomme les inconnus" 'has "$out" "Restes d’apps"' 'has "$out" "com.vieux.agent"' 'has "$out" "dotfiles clean"' \
  'has "$out" "Au démarrage de la session"' 'has "$out" "6 agents de lancement : 2 app, 1 dotfiles, 1 homebrew, 1 inconnu, 1 orphelin"' 'printf "%s\n" "$out" | grep -q "com.inconnu.truc .*inconnu · /bin/sh"'
out="$(dotfiles clean --dry-run 2>&1)"
check "clean --dry-run : liste les restes sans toucher à rien" 'has "$out" "com.vieux.app"' '[ -d "$lb/Caches/com.vieux.app" ]' '[ ! -e "$HOME/.Trash/com.vieux.app" ]'
out="$(printf 'c\ni\nc\n' | dotfiles clean 2>&1)"
check "clean : Corbeille (jamais de suppression), agent déchargé d'abord, un reste ignoré pour de bon" \
  '[ ! -e "$lb/Caches/com.vieux.app" ] && [ -f "$HOME/.Trash/com.vieux.app/c/f" ]' \
  '[ ! -e "$lb/LaunchAgents/com.vieux.agent.plist" ] && [ -f "$HOME/.Trash/com.vieux.agent.plist" ]' \
  'grep -q "bootout.*com.vieux.agent.plist" "$HOME/.mock-launchctl.log"' \
  '[ -f "$lb/Preferences/com.vieux.app.plist" ] && grep -q "Preferences/com.vieux.app.plist" "$cfg" && grep -q "source = \"residu\"" "$cfg"' \
  'has "$out" "1 ignoré"'
S="$(dotfiles status --json)"
check "après le ménage : l'ignoré n'est plus signalé ; app unignore le rend" \
  '[ "$(js ".residues|length")" = 0 ]' '[ "$(js ".packages.ignored")" = "$ign0" ]' \
  'dotfiles app unignore Preferences/com.vieux.app.plist >/dev/null 2>&1; S="$(dotfiles status --json)"; [ "$(js ".residues|length")" = 1 ]'
unset DOTFILES_LIBRARY DOTFILES_APP_DIRS
S="$(dotfiles status --json)"

journey "Je vois l'état du Mac dans la barre des menus"
plug="$HOME/.config/dotfiles/swiftbar/dotfiles.5m.sh"; plist="$HOME/Library/LaunchAgents/io.dotfiles.status.plist"
check "le plugin, sans état calculé, propose de le calculer" \
  'mv "$HOME/.local/state/dotfiles/status.json" "$T/status.bak" 2>/dev/null; out="$("$plug")"; mv "$T/status.bak" "$HOME/.local/state/dotfiles/status.json" 2>/dev/null; has "$out" "sfimage=questionmark.circle" && has "$out" "param1=menubar param2=refresh"'
dotfiles menubar on >/dev/null 2>&1
check "menubar on : SwiftBar au catalogue, dossier de plugins réglé, agent horaire chargé" \
  'apps_in_cfg | grep -q "cask:swiftbar" && brew list --cask --versions swiftbar' \
  '[ "$(defaults read com.ameba.SwiftBar PluginDirectory)" = "$HOME/.config/dotfiles/swiftbar" ]' \
  'grep -q "<string>$HOME/.local/bin/dotfiles</string><string>menubar</string><string>refresh</string>" "$plist" && grep -q "<integer>3600</integer>" "$plist"' \
  'grep -q "^bootstrap gui/$(id -u) $plist" "$HOME/.mock-launchctl.log"' \
  '[ "$(py "print(d[\"data\"][\"menubar\"])")" = True ]'
check "l'état est recalculé et SwiftBar prévenu, aussi après un nettoyage" \
  'grep -q "swiftbar://refreshplugin?name=dotfiles" "$HOME/.mock-open.log"' \
  ': > "$HOME/.mock-open.log"; printf "\n\n\n\n\n" | dotfiles clean >/dev/null 2>&1; grep -q "refreshplugin" "$HOME/.mock-open.log"' \
  ': > "$HOME/.mock-open.log"; dotfiles menubar refresh >/dev/null 2>&1; grep -q "refreshplugin" "$HOME/.mock-open.log"'
st() { S="$(dotfiles status --json "$@")"; }; js() { printf '%s' "$S" | jq -r "$1"; }
jq '.level = "warn" | .packages.undeclared = [{"source":"brew","name":"wget2"}] | .packages.orphans = ["x264"]
    | .tokens = [{"name":"bedrock","expires":"2026-12-13","state":"soon","days":5},{"name":"gh","expires":"2027-01-01","state":"ok","days":30}]
    | .space.total_kb = 1363149 | .updates.brew = ["gh","mise"]' "$HOME/.local/state/dotfiles/status.json" > "$T/s.json"
cp "$T/s.json" "$HOME/.local/state/dotfiles/status.json"; out="$("$plug")"
check "à regarder : icône orange avec le nombre de points, chaque point mène à l'action" \
  '[ "$(printf "%s\n" "$out" | head -1)" = "2 | sfimage=exclamationmark.triangle.fill color=#B26A00,#FFC14D" ]' \
  'has "$out" "^1 dépendance orpheline | sfimage=leaf bash=" && ! has "$out" "^1 dépendance orpheline .*color="' \
  'has "$out" "^1 outil hors catalogue | .*param1=clean terminal=true"' 'has "$out" "^--wget2 |"' \
  'has "$out" "^bedrock : expire dans 5 j | .*param1=set param2=bedrock terminal=true"' \
  'has "$out" "^1,3 Go récupérables |"' \
  'has "$out" "^2 mises à jour |"' 'has "$out" "^--Tout mettre à jour | .*param1=upgrade terminal=true"' \
  'has "$out" "^--mise | .*param1=upgrade param2=mise terminal=true"' \
  'has "$out" "^Rafraîchir | .*param1=menubar param2=refresh terminal=false"'
jq '.level = "alert" | .tokens[0].state = "expired"' "$T/s.json" > "$HOME/.local/state/dotfiles/status.json"
check "à traiter : icône rouge" 'has "$("$plug" | head -1)" "sfimage=xmark.octagon.fill color=#C62828"'
jq '.level = "ok" | .packages.undeclared = [] | .packages.orphans = [] | .tokens = []' "$T/s.json" > "$HOME/.local/state/dotfiles/status.json"
check "Mac propre : une coche, sans nombre" '[ "$("$plug" | head -1)" = "| sfimage=checkmark.seal" ]' 'has "$("$plug")" "Paquets en ordre"'
check "dotfiles upgrade <paquet> ne met à jour que ce paquet ; nom invalide refusé" \
  ': > "$HOME/.mock-brew/upgrades"; dotfiles upgrade gh >/dev/null 2>&1' '[ "$(cat "$HOME/.mock-brew/upgrades")" = "gh" ]' \
  '! dotfiles upgrade "gh; rm -rf ~" >/dev/null 2>&1'
dotfiles menubar refresh >/dev/null 2>&1
mkdir -p "$T/mes-plugins"; defaults write com.ameba.SwiftBar PluginDirectory "$T/mes-plugins"; dotfiles menubar on >/dev/null 2>&1
check "si SwiftBar a déjà un dossier de plugins, le plugin y est ajouté par un lien" \
  '[ -L "$T/mes-plugins/dotfiles.5m.sh" ] && [ "$(readlink "$T/mes-plugins/dotfiles.5m.sh")" = "$plug" ]'
dotfiles menubar off >/dev/null 2>&1
check "menubar off : agent et lien retirés, SwiftBar gardé" \
  '[ ! -f "$plist" ] && [ ! -e "$T/mes-plugins/dotfiles.5m.sh" ]' 'grep -q "^bootout gui/$(id -u)/io.dotfiles.status" "$HOME/.mock-launchctl.log"' \
  '[ "$(py "print(d[\"data\"][\"menubar\"])")" = False ]' 'brew list --cask --versions swiftbar' \
  ': > "$HOME/.mock-open.log"; dotfiles menubar refresh >/dev/null 2>&1; ! grep -q "refreshplugin" "$HOME/.mock-open.log"'
dotfiles menubar on >/dev/null 2>&1   # gardé actif : l'export doit le transporter

journey "Je reprends mes serveurs MCP configurés à la main (jetons en clair)"
cj="$HOME/.claude.json"; ocj="$HOME/.config/opencode/opencode.json"
cat > "$cj" <<'JSON'
{"numStartups": 3, "mcpServers": {
  "flux": {"type": "stdio", "command": "npx", "args": ["-y", "flux-mcp"],
          "env": {"MCP_MODE": "stdio", "FLUX_API_URL": "https://flux.example.com", "FLUX_API_KEY": "fluxsecret_ABCDEFGH"}},
  "grille": {"command": "npx", "args": ["mcp-remote", "https://grille.example.com/mcp/abc", "--header", "x-mcp-token: ncsecret_ABCDEFGH"]},
  "outil-http": {"type": "http", "url": "https://outil.example/mcp", "headers": {"Authorization": "Bearer bearsecret_XYZ12345"}},
  "perso": {"type": "stdio", "command": "mon-serveur", "args": [], "env": {}},
  "bad": {"type": "stdio", "command": "outil", "args": ["--key", "ghp_0123456789abcdefghij"], "env": {}}}}
JSON
mkdir -p "$HOME/.claude/backups"; cp "$cj" "$HOME/.claude/backups/.claude.json.backup.1"
out="$(printf 'o\no\no\no\no\n' | dotfiles mcp adopt 2>&1)"
check "adopt : quatre serveurs repris, celui au jeton dans les arguments laissé tel quel" \
  '[ "$(py "print(len(d[\"data\"][\"mcp\"]))")" = 4 ]' 'has "$out" "jeton dans les arguments"' \
  '[ "$(jq -r ".mcpServers.bad.args[1]" "$cj")" = ghp_0123456789abcdefghij ] && [ "$(jq .numStartups "$cj")" = 3 ]'
check "adopt : jetons dans le trousseau, variables ordinaires gardées dans la config" \
  '[ "$(secret get mcp-flux)" = fluxsecret_ABCDEFGH ] && [ "$(secret get mcp-grille)" = ncsecret_ABCDEFGH ] && [ "$(secret get mcp-outil-http)" = bearsecret_XYZ12345 ]' \
  '[ "$(py "m={x[\"name\"]:x for x in d[\"data\"][\"mcp\"]};print(m[\"flux\"][\"vars\"][\"FLUX_API_URL\"], m[\"flux\"][\"secrets\"][\"FLUX_API_KEY\"], m[\"outil-http\"][\"header_prefix\"].strip())")" = "https://flux.example.com mcp-flux Bearer" ]'
check "Claude Code : serveurs lancés par le lanceur, en-têtes passés par mcp-remote, aucun jeton" \
  '[ "$(jq -r ".mcpServers.flux.command" "$cj")" = "$HOME/.local/bin/dotfiles-secret-exec" ]' \
  '[ "$(jq -c ".mcpServers.flux.args" "$cj")" = "[\"FLUX_API_KEY=mcp-flux\",\"--\",\"npx\",\"-y\",\"flux-mcp\"]" ]' \
  '[ "$(jq -r ".mcpServers.flux.env.FLUX_API_URL" "$cj")" = https://flux.example.com ]' \
  '[ "$(jq -c ".mcpServers.grille.args" "$cj")" = "[\"DOTFILES_MCP_HEADER=mcp-grille\",\"--\",\"npx\",\"-y\",\"mcp-remote@0.18.1\",\"https://grille.example.com/mcp/abc\",\"--header\",\"x-mcp-token:{{DOTFILES_MCP_HEADER}}\"]" ]' \
  '[ "$(jq -r ".mcpServers[\"outil-http\"].args[0]" "$cj")" = "DOTFILES_MCP_HEADER=mcp-outil-http:Bearer " ]' \
  '[ "$(jq -c ".mcpServers.perso" "$cj")" = "{\"type\":\"stdio\",\"command\":\"mon-serveur\",\"args\":[],\"env\":{}}" ]'
check "mcp-remote est épinglé à une version précise, jamais la dernière publiée (régression)" \
  '[ -n "$(jq -r ".mcpServers.grille.args[4]" "$cj" | grep -E "^mcp-remote@[0-9]+\\.[0-9]+\\.[0-9]+$")" ]' \
  '[ -n "$(jq -r ".mcp.servers.grille.command[5]" "$ocj" | grep -E "^mcp-remote@[0-9]+\\.[0-9]+\\.[0-9]+$")" ]'
check "opencode : la même liste, au format d'opencode" \
  '[ "$(jq -r ".mcp.servers.flux.command[0], .mcp.servers.flux.environment.FLUX_API_URL, .mcp.servers.flux.type" "$ocj" | paste -sd,)" = "$HOME/.local/bin/dotfiles-secret-exec,https://flux.example.com,local" ]' \
  '[ "$(jq -r ".mcp.servers | keys | join(\",\")" "$ocj")" = "flux,grille,outil-http,perso" ]'
check "adopt : sauvegardes en clair supprimées sur accord, conseil de renouveler" \
  '[ ! -e "$HOME/.claude/backups/.claude.json.backup.1" ]' 'has "$out" "renouvelle-les"'
check "adopt relancé : rien de nouveau" \
  'printf "" | dotfiles mcp adopt >/dev/null 2>&1; [ "$(py "print(len(d[\"data\"][\"mcp\"]))")" = 4 ]'
check "le lanceur : jeton (avec préfixe) dans la variable, {{VAR}} transmis tel quel à la commande" \
  '[ "$(dotfiles-secret-exec H=mcp-outil-http:Bearer\  -- sh -c "printf %s\|%s \"\$H\" \"\$1\"" x "a:{{H}}")" = "Bearer bearsecret_XYZ12345|a:\${H}" ]' \
  '! dotfiles-secret-exec PATH=mcp-flux -- true 2>/dev/null' '! dotfiles-secret-exec X=inconnu -- true 2>/dev/null' '! dotfiles-secret-exec -- true 2>/dev/null'

journey "J'ajoute un serveur MCP"
printf 'outsecret_1234567\noutsecret_1234567\n\n' | dotfiles mcp add outil --var REGION=eu --secret API_TOKEN --tools claude -- npx -y outil "arg avec espace" >/dev/null 2>&1
check "variables, jeton, espaces dans les arguments ; limité à Claude Code" \
  '[ "$(jq -c ".mcpServers.outil.args" "$cj")" = "[\"API_TOKEN=mcp-outil\",\"--\",\"npx\",\"-y\",\"outil\",\"arg avec espace\"]" ]' \
  '[ "$(jq -r ".mcpServers.outil.env.REGION" "$cj")" = eu ] && [ "$(secret get mcp-outil)" = outsecret_1234567 ]' \
  '[ "$(jq ".mcp.servers.outil" "$ocj")" = null ]' 'dotfiles mcp list | grep -q "^  outil .*claude .*mcp-outil ✓"'
check "saisies refusées : doublon, jeton en clair dans --var, --secret sur une adresse, outil inconnu" \
  '! dotfiles mcp add perso -- x >/dev/null 2>&1' \
  '! dotfiles mcp add y --var K=ghp_0123456789abcdefghij -- x >/dev/null 2>&1' \
  '! dotfiles mcp add y --url https://y.example --secret T >/dev/null 2>&1' \
  '! dotfiles mcp add y --tools vim -- x >/dev/null 2>&1' '! grep -q "name = \"y\"" "$cfg"'
dotfiles mcp remove flux >/dev/null 2>&1
check "retirer un serveur : des deux outils et du trousseau, les autres intacts" \
  '[ "$(jq ".mcpServers.flux" "$cj")" = null ] && [ "$(jq ".mcp.servers.flux" "$ocj")" = null ]' \
  '! secret get mcp-flux >/dev/null 2>&1' '[ "$(jq -r ".mcpServers.bad.command" "$cj")" = outil ]'
mkdir -p "$HOME/.claude/skills/ma-skill" "$HOME/.claude/hooks" "$HOME/.claude/projects/p"
echo "# Mes règles" > "$HOME/.claude/CLAUDE.md"; echo "skill" > "$HOME/.claude/skills/ma-skill/SKILL.md"
printf '#!/bin/sh\necho hook\n' > "$HOME/.claude/hooks/avant.sh"; chmod +x "$HOME/.claude/hooks/avant.sh"
echo "historique" > "$HOME/.claude/projects/p/session.jsonl"

journey "Ménage fin : caches JS, versions mise, orphelines une par une"
mk() { mkdir -p "$1"; dd if=/dev/zero of="$1/blob" bs=1024 count="$2" 2>/dev/null; }
mk "$HOME/.yarn/berry/cache" 2048; mk "$HOME/Library/pnpm/store" 3072; mk "$HOME/.cache/node/corepack" 1536
mk "$HOME/.local/share/mise/installs/node/18.20.0" 4096; echo node@18.20.0 > "$HOME/.mock-mise/prunable"
mkdir -p "$HOME/.local/share/mise/installs/ruby/3.3.0/lib"
printf 'xx/opt/homebrew/opt/x264/lib/libx264.dylib\0yy' > "$HOME/.local/share/mise/installs/ruby/3.3.0/lib/openssl.bundle"
rm -f "$HOME/.mock-brew/formula/ffmpeg" "$HOME/.mock-brew/formula/sox"
echo dep > "$HOME/.mock-brew/formula/lame"; echo dep > "$HOME/.mock-brew/formula/x264"
st; txt="$(dotfiles status --cached 2>&1)"
check "status : caches Yarn 4, pnpm, Corepack et anciennes versions mise comptés" \
  '[ "$(js "[.space.caches[].name] | map(select(. == \"yarn-berry\" or . == \"pnpm\" or . == \"corepack\")) | length")" = 3 ]' \
  '[ "$(js ".space.mise_prune[0].version")" = node@18.20.0 ] && [ "$(js ".space.mise_prune[0].kb")" -ge 4096 ]' \
  'has "$txt" "mise prune : node@18.20.0"'
check "status : orpheline liée par un runtime mise signalée ; les orphelines ne sont pas une alerte" \
  '[ "$(js ".packages.orphans_used[0].name, .packages.orphans_used[0].used_by" | paste -sd,)" = "x264,ruby@3.3.0" ]' \
  'has "$txt" "x264 (utilisée par ruby@3.3.0)" && has "$txt" "du ménage, pas une dérive"' \
  '[ "$(js "if (.packages.undeclared|length) + (.packages.missing|length) == 0 and ([.tokens[] | select(.state == \"soon\" or .state == \"expired\")] | length) == 0 then .level else \"ok\" end")" = ok ]'
nu="$(js ".packages.undeclared|length")"; ans=""; i=0; while [ $i -lt "$nu" ]; do ans="${ans}p\n"; i=$((i + 1)); done
out="$(printf "${ans}\n\n$(printf 'o\\n%.0s' 1 2 3 4 5 6 7 8 9 10 11 12)" | dotfiles clean 2>&1)"
check "clean : orphelines une par une — Entrée retire, Entrée garde celle qu'utilise mise (au catalogue)" \
  'has "$out" "lame ? \[R/g/i/p\]   ✓ lame retiré"' \
  'brew list --versions x264 && [ "$(cat "$HOME/.mock-brew/formula/x264")" = request ] && apps_in_cfg | grep -q "brew:x264"' \
  'has "$out" "x264 (utilisée par ruby@3.3.0, hors Homebrew) ? \[r/G/i/p\]"'
check "clean : caches JS vidés, anciennes versions mise retirées" \
  '[ -z "$(ls -A "$HOME/.yarn/berry/cache")" ] && [ -z "$(ls -A "$HOME/Library/pnpm/store")" ] && [ -z "$(ls -A "$HOME/.cache/node/corepack")" ]' \
  '[ ! -e "$HOME/.local/share/mise/installs/node/18.20.0" ] && has "$out" "versions qu’aucun projet connu n’utilise : node@18.20.0"'

journey "Les jetons de tous les formats courants sont reconnus (un seul motif partagé)"
pat_has() { ( . "$HOME/.local/lib/dotfiles/common.sh"; printf '%s' "$1" | grep -Eq "$SECRET_PATTERN" ); }
brain_has() { python3 -c "
import importlib.machinery as m, importlib.util as u, sys
l = m.SourceFileLoader('brain', sys.argv[1]); sp = u.spec_from_loader('brain', l); mod = u.module_from_spec(sp); l.exec_module(mod)
sys.exit(0 if mod.scan_text('memoire/x.md', sys.argv[2]) else 1)" "$HOME/.local/bin/dotfiles-brain" "$1"; }
# Exemples fabriqués (jamais de vrais jetons) : le préfixe est coupé pour que le dépôt n'en contienne aucun en clair
samples=(
  "GitLab PAT|gl""pat-0123456789abcdefghij" "GitLab trigger|gl""ptt-0123456789abcdef0123456789abcdef01234567"
  "GitLab deploy|gl""dt-0123456789abcdefghij" "GitLab runner|gl""rt-0123456789abcdefghij" "GitLab SCIM|gl""soat-0123456789abcdefghij"
  "GitHub PAT fin|github""_pat_11AAAAAAA0abcdefghijklmnop" "GitHub classique|gh""p_0123456789abcdefghijklmnopqrstuvwxyz"
  "OpenAI / Anthropic|s""k-ant-0123456789abcdefghijkl" "Bedrock|AB""SKQmVkcm9ja0FQSUtleS0wMTIzNDU2Nzg5"
  "Slack bot|xo""xb-123456789012-0123456789abcdef" "Slack utilisateur|xo""xp-123456789012-0123456789abcdef"
  "AWS clé d'accès|AK""IAIOSFODNN7EXAMPLE" "AWS temporaire|AS""IAIOSFODNN7EXAMPLE" "npm|np""m_abcdefghijklmnopqrstuvwxyz0123456789"
)
ok_all=1; bad=""
for e in "${samples[@]}"; do
  n="${e%%|*}"; v="${e#*|}"
  pat_has "export X=$v # note" || { ok_all=0; bad="$bad bash:$n"; }
  brain_has "clé : $v" || { ok_all=0; bad="$bad brain:$n"; }
done
check "chaque format (GitLab, GitHub, OpenAI/Anthropic, Bedrock, Slack, AWS, npm) est reconnu par le motif du shell et par celui du brain" '[ $ok_all = 1 ]' '[ -z "$bad" ]'
ok_none=1; bad=""
for v in "npm_config_registry_url_override_value" "NPM_CONFIG_CACHE_DIRECTORY_PATH" "AKIAIOSFODNN7EXAMPLEXTRA" "XAKIAIOSFODNN7EXAMPLE" "npm_abcdefghijklmnopqrstuvwxyz0123456789ABC" "glpat-court" "un texte ordinaire avec des mots, des tirets et des chiffres 12345"; do
  pat_has "$v" && { ok_none=0; bad="$bad $v"; }
done
check "du texte ordinaire (variables npm_config_…, mots en majuscules, jeton trop court) n'est pas pris pour un jeton" '[ $ok_none = 1 ]' '[ -z "$bad" ]'
check "le filtre d'historique de zsh lit le même fichier" \
  'grep -q "secret-pattern" "$REPO/home/dot_config/zsh/functions.zsh"' '[ "$(wc -l < "$HOME/.local/lib/dotfiles/secret-pattern")" = 1 ]'
printf 'workspace_root = "~/workspace"\n[data]\nkey = "%s"\n' "AK""IAIOSFODNN7EXAMPLE" > "$T/aws.toml"
check "un export qui contient une clé AWS est refusé à l'import" '! dotfiles import "$T/aws.toml" >/dev/null 2>&1'

# Clés de test : une fausse clé « GitHub » (gpg, empreinte épinglée par l'env) et une autre, non fiable.
journey "Je formate : export, Mac vierge, réimport"
exp="$T/sauvegarde/mon-mac.toml"; mkdir -p "$T/sauvegarde"
check "export : la section [data] complète, sans aucun jeton, refus d'écraser" \
  'dotfiles export "$exp" >/dev/null 2>&1' \
  'python3 -c "import tomllib,sys;a=tomllib.load(open(sys.argv[1],\"rb\"));b=tomllib.load(open(sys.argv[2],\"rb\"));assert a[\"data\"]==b[\"data\"]" "$exp" "$cfg"' \
  '! grep -q sourceDir "$exp"' '! grep -Eq "$SECRETS" "$exp"' \
  '! dotfiles export "$exp" >/dev/null 2>&1' 'dotfiles export "$exp" --force >/dev/null 2>&1'
check "export : ma config Claude Code voyage avec, sans l'historique des sessions" \
  'grep -q "^\[claude\]" "$exp"' \
  'sed -n "s/^files = \"\(.*\)\"$/\1/p" "$exp" | base64 -d | tar -tzf - | grep -q "skills/ma-skill/SKILL.md"' \
  '! sed -n "s/^files = \"\(.*\)\"$/\1/p" "$exp" | base64 -d | tar -tzf - | grep -q projects'
echo "ghp_0123456789abcdefghij" > "$HOME/.claude/commands/fuite.md" 2>/dev/null || { mkdir -p "$HOME/.claude/commands"; echo "ghp_0123456789abcdefghij" > "$HOME/.claude/commands/fuite.md"; }
check "un jeton dans ~/.claude bloque l'export" \
  'out="$(dotfiles export "$T/x.toml" 2>&1)"; [ ! -e "$T/x.toml" ] && has "$out" "commands/fuite.md"'
rm -rf "$HOME/.claude/commands"
cp "$exp" "$T/fuite.toml"; printf '\n[data.oups]\ntoken = "ghp_0123456789abcdefghij"\n' >> "$T/fuite.toml"   # gitleaks:allow (faux jeton de test)
check "un export ou un fichier qui contient un jeton est refusé" \
  '! dotfiles import "$T/fuite.toml" >/dev/null 2>&1' \
  'cp "$cfg" "$T/cfg.bak"; printf "\n[data.oups]\nnote = \"ghp_0123456789abcdefghij\"\n" >> "$cfg"' \
  '! dotfiles export "$T/x.toml" >/dev/null 2>&1 && [ ! -e "$T/x.toml" ]' 'cp "$T/cfg.bak" "$cfg"'
# Motifs larges (contexte.py) : une clé privée ou « mot de passe : valeur » bloquent aussi l'export (#220)
mkdir -p "$HOME/.claude/skills/ma-skill"; cp "$HOME/.claude/skills/ma-skill/SKILL.md" "$T/skill.bak"
printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\n' >> "$HOME/.claude/skills/ma-skill/SKILL.md"   # gitleaks:allow (en-tête seul)
check "une clé privée dans ~/.claude bloque l'export, avec le fichier et la ligne (#220)" \
  'out="$(dotfiles export "$T/x.toml" 2>&1)"; [ ! -e "$T/x.toml" ] && has "$out" "skills/ma-skill/SKILL.md:"'
cp "$T/skill.bak" "$HOME/.claude/skills/ma-skill/SKILL.md"
check "« mot de passe : valeur » dans la config bloque l'export" \
  'cp "$cfg" "$T/cfg.bak"; printf "\n[data.oups]\nnote = \"mot de passe : Abcdefghijklmnop1234\"\n" >> "$cfg"' \
  'out="$(dotfiles export "$T/x.toml" 2>&1)"; [ ! -e "$T/x.toml" ] && has "$out" "ressemble à un secret"' 'cp "$T/cfg.bak" "$cfg"'
# Export chiffré (age, phrase de passe), dossier réglé, rappel au-delà de 30 jours
expc="$T/sauvegarde/mon-mac.toml.age"; : > "$HOME/.mock-age.log"
out="$(dotfiles export --chiffre "$expc" 2>&1)"
check "export --chiffre : fichier chiffré (age, phrase de passe), rien de lisible, noté comme dernier export (#220)" \
  'head -1 "$expc" | grep -q "^-----BEGIN AGE ENCRYPTED FILE-----"' '! grep -q "workspace_root" "$expc"' \
  'grep -q "^-p -a -o $expc " "$HOME/.mock-age.log"' 'has "$out" "Chiffré (age)"' \
  'S="$(dotfiles status --json)"; [ "$(js ".export.last")" = "$(date +%Y-%m-%d)" ] && [ "$(js ".export.remind")" = false ]' \
  'grep -q "chiffré" "$HOME/.local/state/dotfiles/dernier-export"'
check "set export dossier : un export sans nom de fichier y va" \
  'dotfiles set export dossier "$T/exports" >/dev/null 2>&1' 'dotfiles export >/dev/null 2>&1 && ls "$T/exports"/dotfiles-*.toml >/dev/null 2>&1' \
  'dotfiles set export dossier "" >/dev/null 2>&1'
printf '%s\t~/x.toml\tclair\n' "$(date_plus -40)" > "$HOME/.local/state/dotfiles/dernier-export"
check "après 30 jours sans export : status et la barre des menus le rappellent" \
  'S="$(dotfiles status --json)"; [ "$(js ".export.remind")" = true ] && [ "$(js ".export.days")" = 40 ]' \
  'dotfiles status | grep -q "Dernier export il y a 40 jours"' \
  'dotfiles menubar refresh >/dev/null 2>&1; bash "$HOME/.config/dotfiles/swiftbar/dotfiles.5m.sh" | grep -q "^Dernier export il y a 40 jours.*param1=export param2=--chiffre"'
# Comparer à un export (#221) : identique, puis un export d'un autre Mac avec un réglage en plus
cp "$exp" "$T/autre.toml"; printf '\n[data.prefs]\n"dock.masquer" = "oui"\n' >> "$T/autre.toml"
check "compare : un export identique (même chiffré) ne montre rien ; un autre montre ce qui n'est que là-bas, et --aligner l'ajoute sur accord, valeur comprise (#221)" \
  'dotfiles compare "$exp" | grep -q "Aucune différence"' 'dotfiles compare "$expc" | grep -q "Aucune différence"' \
  'o="$(dotfiles compare "$T/autre.toml")"; has "$o" "Réglages macOS" && has "$o" "dock.masquer = true  seulement là-bas" && has "$o" "dotfiles compare $T/autre.toml --aligner"' \
  'printf "o\n" | dotfiles compare "$T/autre.toml" --aligner >/dev/null 2>&1; grep -q "dock.masquer\" = \"true" "$cfg"' \
  'dotfiles compare "$T/autre.toml" | grep -q "Aucune différence"'
check "compare sur un Mac neuf : tout l'export est « seulement là-bas » (régression : un état vide inversait les côtés)" \
  'mkdir -p "$T/vide"; o="$(cd / && CHEZMOI_CONFIG="$T/vide.toml" dotfiles compare "$exp" 2>&1)"; has "$o" "seulement là-bas" && ! has "$o" "seulement ici"'
accounts="$(dotfiles account list | tail -n +4 | awk '{ print $1 }')"; nacc="$(printf '%s\n' "$accounts" | grep -c .)"
# ── Nouveau Mac : HOME vierge, Homebrew vide, trousseau vide
export HOME="$T/neuf"; mkdir -p "$HOME/.config/chezmoi"
cfg="$HOME/.config/chezmoi/chezmoi.toml"; bf="$HOME/.config/dotfiles/Brewfile"
printf 'sourceDir = "%s"\n\n[data]\nworkspace_root = "~/workspace"\n' "$REPO" > "$cfg"
chezmoi apply >/dev/null; secret init >/dev/null
# Un jeton par compte (saisie, confirmation, expiration), le dernier laissé vide
answers=""; i=0
for a in $accounts; do i=$((i + 1)); if [ $i = "$nacc" ]; then answers="$answers\n"; else answers="${answers}tok-$a\ntok-$a\n2027-12-31\n"; fi; done
mcps="$(python3 -c "import tomllib,sys;d=tomllib.load(open(sys.argv[1],'rb'))['data'];print(' '.join([x for m in d.get('mcp',[]) for x in list(m.get('secrets',{}).values())+([m['secret']] if 'secret' in m else [])]))" "$exp")"
for m in $mcps; do answers="${answers}tok-$m\ntok-$m\n\n"; done   # puis les jetons des serveurs MCP
check "import d'un export chiffré : une mauvaise phrase de passe ne change rien" \
  'o="$(AGE_MOCK_FAIL=1 dotfiles import "$expc" 2>&1)"; [ $? != 0 ] && has "$o" "Déchiffrement impossible"' '! grep -q "data.accounts\|^\[\[data.account" "$cfg"'
: > "$HOME/.mock-age.log"
out="$(printf "$answers" | dotfiles import "$expc" 2>&1)"
last="$(printf '%s\n' "$accounts" | tail -1)"; first="$(printf '%s\n' "$accounts" | head -1)"
check "import : même config, mêmes comptes et catalogue qu'avant" \
  'python3 -c "import tomllib,sys;a=tomllib.load(open(sys.argv[1],\"rb\"));b=tomllib.load(open(sys.argv[2],\"rb\"));assert a[\"data\"]==b[\"data\"]" "$exp" "$cfg"' \
  'grep -q "^sourceDir = \"$REPO\"" "$cfg"' \
  '[ "$(dotfiles account list | tail -n +4 | wc -l)" = "$nacc" ]' \
  'grep -q "^cask \"swiftbar\"" "$bf" && grep -q "^brew \"tap/perso/outil\"" "$bf"'
check "import : jetons demandés compte par compte ; un jeton sauté est signalé" \
  '[ "$(secret get "$first")" = "tok-$first" ]' '! secret get "$last" >/dev/null 2>&1' \
  'has "$out" "secret set $last"' 'has "$out" "1 jeton à saisir"'
check "import : socle, catalogue, outils IA et barre des menus en place, rien hors catalogue" \
  'brew list --versions starship && brew list --versions sox && brew list --cask --versions swiftbar && brew list --versions tap/perso/outil' \
  'brew list --cask --versions claude-code || brew list --versions opencode' \
  'grep -qxF npm:cowsay "$HOME/.mock-mise/installed" && grep -qxF pypi:black "$HOME/.mock-mise/installed"' \
  'st() { S="$(dotfiles status --json)"; }; st; [ "$(js ".packages.undeclared|length")" = 0 ]' \
  'grep -q "^menubar = true" "$cfg" && [ -f "$HOME/Library/LaunchAgents/io.dotfiles.status.plist" ]'
check "import : config Claude Code restaurée (exécutables compris) et serveurs MCP en place" \
  'grep -q "Mes règles" "$HOME/.claude/CLAUDE.md" && [ -f "$HOME/.claude/skills/ma-skill/SKILL.md" ] && [ -x "$HOME/.claude/hooks/avant.sh" ]' \
  '[ ! -e "$HOME/.claude/projects" ]' \
  '[ "$(jq -r .theme "$HOME/.claude/settings.json")" = dark ] && jq -e ".permissions.deny|index(\"Read(**/.env)\")" "$HOME/.claude/settings.json" >/dev/null' \
  '[ "$(jq -r ".mcpServers.grille.args[0]" "$HOME/.claude.json")" = DOTFILES_MCP_HEADER=mcp-grille ] && [ "$(secret get mcp-grille)" = tok-mcp-grille ] && [ "$(secret get mcp-outil)" = tok-mcp-outil ]'
echo "# Autre version" > "$HOME/.claude/CLAUDE.md"
check "réimporter : mes fichiers Claude modifiés ne sont remplacés que si je dis oui" \
  'printf "n\n" | dotfiles import "$exp" >/dev/null 2>&1; grep -q "Autre version" "$HOME/.claude/CLAUDE.md"' \
  'printf "o\n" | dotfiles import "$exp" >/dev/null 2>&1; grep -q "Mes règles" "$HOME/.claude/CLAUDE.md" && grep -q "Autre version" "$HOME/.claude/.avant-import/CLAUDE.md"'
check "import : une nouvelle clé de signature est créée pour les comptes qui signent" \
  '[ -f "$HOME/.ssh/dotfiles-sign-github-perso" ] && grep -q "gpgsign = true" "$HOME/.config/git/accounts/github-perso.gitconfig"' \
  'has "$out" "Clé de signature de github-perso"'
check "réimporter le même fichier ne redemande que les jetons manquants" \
  'out="$(printf "tok-$last\ntok-$last\n\n" | dotfiles import "$exp" 2>&1)"; has "$out" "Mac réinstallé"' \
  '[ "$(secret get "$last")" = "tok-$last" ]'

# ═══ Module brain (ADR 0003) ═════════════════════════════════════════════════
cp "$cfg" "$T/cfg.avant-archives"; cp -p "$HOME/.claude/settings.json" "$T/settings.avant-archives" 2>/dev/null
# Archives piégées : lien symbolique, lien physique, tube nommé. Rien ne doit arriver dans ~/.claude.
mkarch() { # mkarch NOM COMMANDES… : construit l'archive dans un dossier jetable, écrit $T/NOM.toml
  local n="$1" d="$T/arch-$1"; shift; rm -rf "$d"; mkdir -p "$d"
  ( cd "$d" && mkdir -p skills/x && echo ok > skills/x/SKILL.md && eval "$@" && tar -czf "$T/$n.tgz" skills )
  printf 'workspace_root = "~/workspace"\n[data]\nworkspace_root = "~/workspace"\n\n[claude]\nfiles = "%s"\n' "$(base64 < "$T/$n.tgz" | tr -d '\n')" > "$T/$n.toml"
}
mkarch lien 'ln -s /tmp skills/x/sortie'; mkarch dur 'echo a > skills/a; ln skills/a skills/b'; mkarch tube 'mkfifo skills/x/tube'; mkarch sain 'echo b > skills/x/autre.md'
rm -rf "$HOME/.claude/skills/x"
ok_refus=1
for n in lien dur tube; do
  outx="$(printf 'o\n' | dotfiles import "$T/$n.toml" 2>&1)"; rc=$?
  [ $rc != 0 ] && has "$outx" "lien symbolique ou fichier spécial" || { ok_refus=0; echo "    (pas refusé : $n)"; }
done
check "import : une archive Claude Code avec lien symbolique, lien physique ou fichier spécial est refusée" \
  '[ $ok_refus = 1 ]' '[ ! -e "$HOME/.claude/skills/x/sortie" ] && [ ! -L "$HOME/.claude/skills/x/sortie" ] && [ ! -e "$HOME/.claude/skills/b" ] && [ ! -e "$HOME/.claude/skills/x/tube" ]'
printf 'o\n' | dotfiles import "$T/sain.toml" >/dev/null 2>&1
check "import : une archive sans lien reste acceptée" '[ "$(cat "$HOME/.claude/skills/x/autre.md" 2>/dev/null)" = b ]'
rm -rf "$HOME/.claude/skills/x"
cp "$T/cfg.avant-archives" "$cfg"; [ -f "$T/settings.avant-archives" ] && cp -p "$T/settings.avant-archives" "$HOME/.claude/settings.json"

}
