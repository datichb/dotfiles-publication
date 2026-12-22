# shellcheck shell=bash
# Partie « interface » de tests/run.sh : interface du cockpit dans un navigateur.
# Chargée par run.sh, qui fournit check, journey, new_mac et les autres fonctions communes (ADR 0008).

part_interface() {
  local node="" esb="$REPO/cockpit/ui/node_modules/.bin/esbuild" kind name detail rc browsers
  node="$(HOME="$REAL_HOME" PATH="$CALLER_PATH" node -p process.execPath 2>/dev/null)"
  [ -x "$node" ] || { skip_ui "node absent"; return; }
  [ -x "$esb" ] && [ -d "$REPO/tests/ui/node_modules/playwright-core" ] \
    || { skip_ui "dépendances absentes : npm --prefix cockpit/ui ci && npm --prefix tests/ui ci"; return; }
  # HOME est celui du test : sans cela, Playwright ne retrouverait pas ses navigateurs
  browsers="${PLAYWRIGHT_BROWSERS_PATH:-}"
  if [ -z "$browsers" ]; then
    case "$(uname)" in Darwin) browsers="$REAL_HOME/Library/Caches/ms-playwright" ;; *) browsers="$REAL_HOME/.cache/ms-playwright" ;; esac
  fi

  new_mac; brain_mac; brain_ctx
  dotfiles module add brain --account github-perso --remote "$ctx" >/dev/null 2>&1 </dev/null
  mkdir -p "$HOME/.claude/skills/ui-posee"; printf -- '---\nname: ui-posee\ndescription: Posée à la main\n---\n' > "$HOME/.claude/skills/ui-posee/SKILL.md"
  local w="$T/ui-seed" ui="$T/cockpit-ui-src" tok="ghp_$(printf 'A1b2C3d4E5%.0s' 1 2 3 4)"   # composé ici : aucune forme de jeton dans les sources
  git clone -q "$ctx" "$w" 2>/dev/null
  g() { git -C "$w" -c user.name=t -c user.email=t@t.example "$@" >/dev/null 2>&1; }
  mkdir -p "$w/memoire/pro" "$w/memoire/perso" "$w/memoire/commun" "$w/skills/commun/ui-skill"
  fait() { printf -- '---\nid: %s\ncasquette: %s\nstatut: actif\nsource: test\nepingle: false\n---\n%s\n' "$2" "$1" "$3" > "$w/memoire/$1/$2.md"; }
  fait pro ui-fait-pro "Le pipeline se relance depuis l'onglet CI."
  fait perso ui-fait-perso "Les photos vont sur le disque externe."
  fait commun ui-piege "<img src=x onerror=alert(1)> piège"
  printf -- '---\nname: ui-skill\ndescription: Skill des parcours navigateur\n---\nÉtapes.\n' > "$w/skills/commun/ui-skill/SKILL.md"
  mkdir -p "$w/projets/ui-projet/skills/ui-venue"   # une skill venue avec le projet : signalée seulement
  printf -- '---\nname: ui-venue\ndescription: Venue avec le projet\norigine: projet\n---\nÉtapes.\n' > "$w/projets/ui-projet/skills/ui-venue/SKILL.md"
  printf '[pro]\nconnecteurs = ["notion"]\n\n[perso]\n' > "$w/casquettes.toml"
  mkdir -p "$w/acces"; printf '[[mcp]]\nname = "notion"\nurl = "https://mcp.notion.example/mcp"\ncasquette = "pro"\nportee = "distant"\n' > "$w/acces/connecteurs.toml"
  g add -A; g commit -qm "contenu des parcours navigateur"; g push -q origin main
  local b f
  for b in a-accepter:ui-propose a-refuser:ui-refuse; do
    f="${b#*:}"; b="revue/ui/${b%:*}"
    g checkout -q -b "$b" main; fait pro "$f" "Proposé par la revue."
    g add -A; g commit -qm "revue : $f"; g push -q origin "$b"
  done

  g checkout -q -b revue/ui/a-bloquer main; fait pro ui-secret "Jeton : ${tok:0:40}"
  g add -A; g commit -qm "revue : ui-secret"; g push -q origin revue/ui/a-bloquer
  # Le module s'active avec le faux npm (voir la partie cockpit), puis l'interface réelle remplace le faux app.js
  cp -R "$REPO/cockpit/ui" "$ui"; rm -rf "$ui/node_modules" "$ui/dist"; echo '{}' > "$ui/package-lock.json"
  DOTFILES_COCKPIT_SRC="$ui" dotfiles module add cockpit >/dev/null 2>&1 </dev/null
  cui="$HOME/.local/share/dotfiles/cockpit/ui"
  journey "L'interface du cockpit se compile"
  check "esbuild produit l'interface à partir des sources du dépôt" \
    'PATH="$(dirname "$node"):$PATH" "$esb" "$REPO/cockpit/ui/src/main.ts" --bundle --minify --target=es2020 --log-level=error --outfile="$cui/app.js"' \
    '[ -s "$cui/app.js" ] && cmp -s "$cui/index.html" "$REPO/cockpit/ui/static/index.html"'
  if "$node" -e 'process.exit(process.features.typescript ? 0 : 1)' 2>/dev/null; then
    check "les règles de l'interface qu'aucun parcours n'atteint (node --test)" \
      '(cd "$REPO/cockpit/ui" && "$node" --test "src/**/*.test.ts" >"$T/unit.log" 2>&1)'
  else skip_ui "node --test sur du TypeScript demande Node 22.18 ou plus"; fi

  mac_status_fixture "$HOME/.local/state/dotfiles"
  : > "$T/cockpit.log"; local i=0
  dotfiles cockpit --no-open --port 0 >"$T/cockpit.log" 2>&1 </dev/null &
  CK_PID=$!
  while [ $i -lt 60 ] && ! grep -q 'Cockpit prêt' "$T/cockpit.log" && kill -0 $CK_PID 2>/dev/null; do sleep 0.2; i=$((i + 1)); done
  PLAYWRIGHT_BROWSERS_PATH="$browsers" "$node" "$REPO/tests/ui/parcours.mjs" \
    "$(sed -n 's/^Cockpit prêt : //p' "$T/cockpit.log")" "$ctx" "$HOME/.local/state/dotfiles/cockpit/context" \
    >"$T/ui.log" 2>"$T/ui.err"; rc=$?
  [ -z "${UI_DEBUG:-}" ] || cat "$T/ui.err"
  kill $CK_PID 2>/dev/null; wait $CK_PID 2>/dev/null
  while IFS=$'\t' read -r kind name detail; do
    case "$kind" in
      journey) journey "$name" ;;
      ok) pass=$((pass + 1)); echo "  ok   $name" ;;
      FAIL) fail=$((fail + 1)); echo "  FAIL $name"; echo "       ↳ $detail" ;;
    esac
  done < "$T/ui.log"
  if [ $rc = 3 ]; then skip_ui "aucun navigateur (npx --prefix tests/ui playwright-core install chromium)"
  elif [ $rc != 0 ]; then fail=$((fail + 1)); echo "  FAIL les parcours navigateur se sont arrêtés (code $rc)"; tail -5 "$T/ui.err" | sed 's/^/       /'; fi
}
