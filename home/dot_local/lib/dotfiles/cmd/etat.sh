# shellcheck shell=bash
# dotfiles : dotfiles status, clean et ici.
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── État de la machine (dotfiles status) ─────────────────────────────────────
DOTFILES_STATUS_CACHE="$DOTFILES_STATE_DIR/status.json"

# Outils déclarés (socle + catalogue) absents de la machine. Sortie TSV : source nom origine
declared_missing() {
  local inst; inst="$(installed_all)"
  { socle_entries | awk '{ print $0 "\tsocle" }'; toml_apps | awk '{ print $0 "\tcatalogue" }'; } |
  INST="$inst" awk -F'\t' "$KEY_AWK"'
    BEGIN { n = split(ENVIRON["INST"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); inst[key(f[1], f[2])] = 1 } }
    !inst[key($1, $2)]'
}
brew_orphans() { brew autoremove --dry-run 2>/dev/null | grep -v '^==>' | grep -v '^[[:space:]]*$'; }

# Place que libérerait « brew cleanup », en Ko (0 si rien)
brew_cleanup_kb() {
  brew cleanup --dry-run 2>/dev/null | awk '
    /would free approximately/ {
      for (i = 1; i <= NF; i++) if ($i ~ /^[0-9.]+[KMGT]?B$/) {
        v = $i; u = v; sub(/[KMGT]?B$/, "", v); sub(/^[0-9.]+/, "", u)
        m = (u == "KB") ? 1 : (u == "MB") ? 1024 : (u == "GB") ? 1048576 : (u == "TB") ? 1073741824 : 1 / 1024
        printf "%d\n", v * m; found = 1
      }
    }
    END { if (!found) print 0 }'
}
# Caches d'outils connus, à partir de 1 Mo. Sortie TSV : nom Ko chemin
tool_caches() {
  local n p kb pstore=""
  command -v pnpm >/dev/null 2>&1 && pstore="$(pnpm store path 2>/dev/null)"
  [ -n "$pstore" ] || pstore="$HOME/Library/pnpm/store"
  for n in npm:.npm/_cacache yarn:Library/Caches/Yarn yarn-berry:.yarn/berry/cache "pnpm:$pstore" \
           "corepack:${COREPACK_HOME:-$HOME/.cache/node/corepack}" pip:Library/Caches/pip cargo:.cargo/registry/cache; do
    p="${n#*:}"; case "$p" in /*) ;; *) p="$HOME/$p" ;; esac
    [ -d "$p" ] || continue
    kb="$(du -sk "$p" 2>/dev/null | cut -f1)"
    [ "${kb:-0}" -ge 1024 ] 2>/dev/null && printf '%s\t%s\t%s\n' "${n%%:*}" "$kb" "$p"
  done
}
# Restes d'apps (ADR 0001 § 2) : dossiers et agents de lancement de ~/Library dont l'identifiant de
# bundle (com.éditeur.app) ne correspond à aucune app installée. Heuristique : seuls les noms en
# identifiant sont jugés ; les apps d'Apple, de Homebrew et les ignorés sont écartés. Un agent de
# lancement n'est un reste que si le programme qu'il lance n'existe plus.
# Sortie TSV : dossier (Caches…) chemin identifiant Ko — DOTFILES_LIBRARY et DOTFILES_APP_DIRS pour les tests.
residues() {
  local ign; ign="$(toml_ignored | awk -F'\t' '$1 == "residu" { print $2 }')"
  DOTFILES_IGNORED_RESIDUES="$ign" python3 -I - <<'PY_EOF'
import os, re, sys, plistlib
home = os.path.expanduser("~")
lib = os.environ.get("DOTFILES_LIBRARY") or os.path.join(home, "Library")
appdirs = (os.environ.get("DOTFILES_APP_DIRS") or "/Applications:%s/Applications:/System/Applications" % home).split(":")
ignored = set(filter(None, os.environ.get("DOTFILES_IGNORED_RESIDUES", "").split("\n")))
def plist(path):
    try:
        with open(path, "rb") as f:
            return plistlib.load(f)
    except Exception:
        return None
installed = set(); names = {}
for d in appdirs:
    try:
        entries = os.listdir(d)
    except OSError:
        continue
    for e in entries:
        subs = [os.path.join(d, e)]
        if not e.endswith(".app") and os.path.isdir(subs[0]):   # /Applications/Utilitaires/…
            try: subs = [os.path.join(subs[0], x) for x in os.listdir(subs[0])]
            except OSError: continue
        for a in subs:
            if a.endswith(".app"):
                info = plist(os.path.join(a, "Contents", "Info.plist"))
                if info and info.get("CFBundleIdentifier"):
                    installed.add(str(info["CFBundleIdentifier"]).lower())
                    names[str(info["CFBundleIdentifier"]).lower()] = os.path.basename(a)[:-4]
ID = re.compile(r"^(?:com|org|net|io|app|dev|co|me|fr|de|uk|ch|ai|eu|us)\.[A-Za-z0-9_-]+\.[A-Za-z0-9._-]+$")
SKIP = ("com.apple.", "homebrew.", "com.github.homebrew")
def matches(rid):
    rid = rid.lower()
    return any(rid == i or rid.startswith(i + ".") or i.startswith(rid + ".") for i in installed)
def size_kb(path):
    total = 0
    if os.path.islink(path): return 0
    if os.path.isfile(path): return (os.lstat(path).st_blocks * 512) // 1024
    for root, dirs, files in os.walk(path):
        for n in files:
            try: total += os.lstat(os.path.join(root, n)).st_blocks * 512
            except OSError: pass
    return total // 1024
def program_missing(path):
    info = plist(path)
    if not info: return False                       # illisible : on n'y touche pas
    prog = info.get("Program") or (info.get("ProgramArguments") or [None])[0]
    return bool(prog) and os.path.isabs(str(prog)) and not os.path.exists(str(prog))
if os.environ.get("DOTFILES_SCAN") == "startup":
    # Ce qui démarre avec la session (#218) : chaque agent de ~/Library/LaunchAgents, rattaché à ce qui
    # l'a posé. Sortie TSV : label type (app, homebrew, dotfiles, orphelin, inconnu) propriétaire programme
    base = os.path.join(lib, "LaunchAgents")
    try: agents = sorted(n for n in os.listdir(base) if n.endswith(".plist"))
    except OSError: agents = []
    for n in agents:
        info = plist(os.path.join(base, n)) or {}
        label = str(info.get("Label") or n[:-6])
        prog = str(info.get("Program") or (info.get("ProgramArguments") or [""])[0] or "")
        low = label.lower(); kind, owner = "inconnu", ""
        app = re.search(r"/([^/]+)\.app/", prog)
        if low.startswith("homebrew.mxcl."): kind, owner = "homebrew", label[len("homebrew.mxcl."):]   # brew services
        elif prog and os.path.isabs(prog) and not os.path.exists(prog): kind = "orphelin"
        elif low.startswith("io.dotfiles."): kind, owner = "dotfiles", "dotfiles"
        elif app: kind, owner = "app", app.group(1)
        else:
            hit = [i for i in installed if low == i or low.startswith(i + ".") or i.startswith(low + ".")]
            vendor = ".".join(low.split(".")[:2])
            hit = hit or [i for i in installed if ".".join(i.split(".")[:2]) == vendor and vendor.count(".") == 1]
            if hit: kind, owner = "app", names.get(sorted(hit)[0], sorted(hit)[0])
        print("%s\t%s\t%s\t%s" % (label, kind, owner, prog.replace(home, "~", 1)))
    sys.exit(0)
if not installed:
    sys.exit(0)                                       # aucune app lue (droits, chemin) : on ne juge rien
out = []
for kind in ("Application Support", "Caches", "Preferences", "Containers", "LaunchAgents"):
    base = os.path.join(lib, kind)
    try: names = sorted(os.listdir(base))
    except OSError: continue
    for n in names:
        rid = n[:-6] if n.endswith(".plist") else n
        if not ID.match(rid) or rid.lower().startswith(SKIP) or "%s/%s" % (kind, n) in ignored:
            continue
        path = os.path.join(base, n)
        if kind == "LaunchAgents":
            if not (n.endswith(".plist") and program_missing(path)): continue
        elif matches(rid): continue
        out.append("%s\t%s\t%s\t%d" % (kind, path, rid, size_kb(path)))
print("\n".join(out))
PY_EOF
}
startup_items() { DOTFILES_SCAN=startup residues; }
# Met un reste à la Corbeille (jamais supprimé) ; un agent de lancement est d'abord déchargé.
trash_residue() { # trash_residue DOSSIER CHEMIN
  local kind="$1" path="$2" dest base lib="${DOTFILES_LIBRARY:-$HOME/Library}"
  case "$path" in "$lib/$kind/"?*) ;; *) return 1 ;; esac          # garde-fou : un enfant direct de ce dossier
  [ -e "$path" ] || [ -L "$path" ] || return 0
  [ "$kind" = LaunchAgents ] && launchctl bootout "gui/$(id -u)" "$path" >/dev/null 2>&1
  mkdir -p "$HOME/.Trash" || return 1
  base="$(basename "$path")"; dest="$HOME/.Trash/$base"
  [ -e "$dest" ] && dest="$HOME/.Trash/${base%.plist} $(date +%H.%M.%S).${base##*.}"
  [ -e "$dest" ] && dest="$dest.$$"
  mv "$path" "$dest"
}

# Versions installées par mise qu'aucun projet connu n'utilise plus (mise prune).
# Sortie TSV : outil@version Ko
mise_prunable() {
  command -v mise >/dev/null 2>&1 || return 0
  mise prune --dry-run 2>&1 | grep -oE '[A-Za-z0-9:_./-]+@[A-Za-z0-9._+-]+' | grep -v '^mise@' | sort -u |
  while IFS= read -r tv; do
    local w kb; w="$(mise where "$tv" 2>/dev/null)"
    [ -n "$w" ] && [ -d "$w" ] || continue
    case "$w" in "$HOME"/?*) ;; *) continue ;; esac
    kb="$(du -sk "$w" 2>/dev/null | cut -f1)"
    printf '%s\t%s\n' "$tv" "${kb:-0}"
  done
}
# Bibliothèques Homebrew liées par des runtimes installés par mise (Ruby, Python…) :
# Homebrew ne le sait pas et peut les juger orphelines. Sortie TSV : formule outil@version
mise_brew_refs() {
  local d="${MISE_DATA_DIR:-$HOME/.local/share/mise}/installs" pfx
  [ -d "$d" ] || return 0
  pfx="$(brew --prefix 2>/dev/null)"; [ -n "$pfx" ] || return 0
  find "$d" -type f \( -name '*.dylib' -o -name '*.so' -o -name '*.so.*' -o -name '*.bundle' -o -name '*.node' \) -size -100M 2>/dev/null |
  while IFS= read -r f; do
    r="${f#"$d"/}"; tv="$(printf '%s' "$r" | cut -d/ -f1)@$(printf '%s' "$r" | cut -d/ -f2)"
    grep -aoE "$pfx/(opt|Cellar)/[A-Za-z0-9@._+-]+" "$f" 2>/dev/null | sed "s|^$pfx/[^/]*/||" | sort -u |
      while IFS= read -r n; do printf '%s\t%s\n' "$n" "$tv"; done
  done | sort -u
}
# orphans_used ORPHELINES — « formule\tutilisée par » pour celles liées par mise
orphans_used() {
  [ -n "$1" ] || return 0
  # La liste passe par l'environnement : l'awk de macOS refuse un retour à la ligne dans « -v »
  mise_brew_refs | LIST="$1" awk -F'\t' '
    BEGIN { n = split(ENVIRON["LIST"], a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") o[a[i]] = 1 }
    ($1 in o) { u[$1] = (u[$1] == "" ? "" : u[$1] ", ") $2 }
    END { for (k in u) printf "%s\t%s\n", k, u[k] }'
}

# Jetons. Sortie TSV : nom expiration état (expired, soon, ok, none) jours restants
token_states() {
  [ -s "$DOTFILES_EXPIRY_FILE" ] || return 0
  local name exp rest d
  while IFS="$(printf '\t')" read -r name exp rest; do
    [ -n "$name" ] || continue
    case "$exp" in ""|none) printf '%s\tnone\tnone\t\n' "$name"; continue ;; esac
    d="$(days_until "$exp")" || d=""
    local rn=""; case "$(account_field "$(secret_base "$name")" 2 2>/dev/null)" in github|gitlab) rn=1 ;; esac   # dotfiles token renew sait le faire
    if [ -z "$d" ]; then printf '%s\t%s\tnone\t\t%s\n' "$name" "$exp" "$rn"
    elif [ "$d" -lt 0 ]; then printf '%s\t%s\texpired\t%s\t%s\n' "$name" "$exp" "$d" "$rn"
    elif [ "$d" -le 14 ]; then printf '%s\t%s\tsoon\t%s\t%s\n' "$name" "$exp" "$d" "$rn"
    else printf '%s\t%s\tok\t%s\t%s\n' "$name" "$exp" "$d" "$rn"; fi
  done < "$DOTFILES_EXPIRY_FILE"
}
human_kb() { awk -v k="$1" 'BEGIN { if (k >= 1048576) printf "%.1f Go", k / 1048576; else if (k >= 1024) printf "%.0f Mo", k / 1024; else printf "%d Ko", k }' | tr . ,; }

# Calcule l'état et l'écrit en JSON dans le cache ; affiche le chemin du cache
# État du module brain pour status et la barre des menus (JSON ; null sans le module).
# Rien de lent ni d'interactif : git en local, et les trousseaux sont interrogés sans lire de jeton.
brain_status_json() {
  brain_enabled || { echo null; return 0; }
  local bj names c kc secs name dest cas="[]" miss row t found
  bj="$(brain_run status --json 2>/dev/null)"; printf '%s' "$bj" | jq -e . >/dev/null 2>&1 || bj='{}'
  if background_run; then
    # Pas de sondage des trousseaux en arrière-plan : on garde ce que le dernier calcul interactif a vu
    cas="$(jq -c '.brain.casquettes // []' "$DOTFILES_STATUS_CACHE" 2>/dev/null)"; [ -n "$cas" ] || cas="[]"
  elif casquettes_active; then
    names="$(casquette_names; echo commun)"
    secs="$(known_secrets; jq -r '(.mcp_shared // [])[]? | select(type == "object") | ((.secrets // {} | to_entries | map(.value)) + [.secret // empty])[]' "$HOME/.config/dotfiles/state.json" 2>/dev/null | sort -u)"
    # Une passe par secret (#120) : ses trousseaux possibles une seule fois, le premier est sa casquette ;
    # introuvable dans tous : manquant. Sortie : trousseau de destination<TAB>nom manquant
    local missing_all="" targets
    for name in $secs; do
      targets="$(cd / && kc_targets "$name" 2>/dev/null | cut -f1)"; [ -n "$targets" ] || continue
      found=0
      for t in $targets; do
        if { [ "$t" = "$DOTFILES_KEYCHAIN" ] || kc_exists "$t"; } && _kc_has_in "$t" "$name"; then found=1; break; fi
      done
      [ $found = 1 ] || missing_all="$missing_all$(printf '%s\t%s' "${targets%%
*}" "$name")
"
    done
    for c in $names; do
      kc="$(kc_file "$c")"
      miss="$(printf '%s' "$missing_all" | awk -F'\t' -v k="$kc" '$1 == k { printf " %s", $2 }')"
      row="$(jq -cn --arg n "$c" --arg kc "${kc%.keychain-db}" --argjson present "$(kc_exists "$kc" && echo true || echo false)" --arg m "$miss" \
        --arg sym "$(awk -F'\t' -v c="$c" '$1 == c { print $2 }' "$DOTFILES_STATE_DIR/casquettes-apparence.tsv" 2>/dev/null)" \
        '{name: $n, symbole: $sym, keychain: $kc, present: $present, missing_secrets: ($m | split(" ") | map(select(length > 0)))}')"
      cas="$(printf '%s' "$cas" | jq -c --argjson r "$row" '. + [$r]')"
    done
  fi
  jq -cn --argjson b "$bj" --argjson c "$cas" '{
      enabled: true, cloned: ($b.cloned // false), remote: ($b.remote // ""), local: ($b.local // false),
      sync: {ahead: ($b.ahead // 0), behind: ($b.behind // 0), dirty: ($b.dirty // 0), conflicts: ($b.conflicts // 0),
             last_sync: ($b.last_sync // null), last_sync_ok: ($b.last_sync_ok // null)},
      proposals: ($b.proposals // {branches: 0, inbox: 0}), casquettes: $c,
      review: ($b.review.derniere // null | if . == null then null else {status: .status, error: (.error // ""), quand: (.quand // "")} end)}'
}

status_compute() {
  local have_brew=0 missing="" undecl="" orphans="" oused="" outdated="" brew_kb=0 caches tokens prune resid startup brain level=ok tmp
  command -v brew >/dev/null 2>&1 && have_brew=1
  export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1
  # Les collectes (brew, npm, mise, git…) sont indépendantes et lentes : elles tournent en parallèle,
  # chacune écrit dans son fichier ; le résultat est relu ici, dans le même ordre qu'avant.
  local wd pids="" behind news
  wd="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-status.XXXXXX")" || return 1
  trap 'kill $pids 2>/dev/null; rm -rf "$wd"; trap - INT TERM; exit 130' INT TERM
  sc_bg() { local n="$1"; shift; ( "$@" > "$wd/$n" 2>/dev/null ) & pids="$pids $!"; }
  sc_orphans() { brew_orphans > "$wd/orphans"; orphans_used "$(cat "$wd/orphans")" > "$wd/oused"; }
  sc_outdated() { brew outdated --quiet | grep -vE '(^|/)dotfiles$'; }   # dotfiles : dotfiles update (ADR 0020)
  if [ $have_brew = 1 ]; then
    sc_bg missing declared_missing; sc_bg undecl undeclared; sc_bg orphans sc_orphans
    sc_bg outdated sc_outdated; sc_bg brew_kb brew_cleanup_kb
  fi
  sc_bg caches tool_caches; sc_bg prune mise_prunable; sc_bg resid residues; sc_bg startup startup_items; sc_bg brain brain_status_json
  sc_bg fetch repo_fetch
  sc_tamper() { if dotfiles_tampered; then echo true; else echo false; fi; }
  sc_bg tamper sc_tamper
  sc_bg hooks local_hookspaths
  sc_bg prefs prefs_drift
  tokens="$(token_states)"
  local cockpit=false; cockpit_enabled && cockpit=true
  wait $pids
  trap - INT TERM
  if [ $have_brew = 1 ]; then
    missing="$(cat "$wd/missing")"; undecl="$(cat "$wd/undecl")"; orphans="$(cat "$wd/orphans")"; oused="$(cat "$wd/oused")"
    outdated="$(cat "$wd/outdated")"; brew_kb="$(cat "$wd/brew_kb")"
  fi
  caches="$(cat "$wd/caches")"; prune="$(cat "$wd/prune")"; resid="$(cat "$wd/resid")"; startup="$(cat "$wd/startup")"; brain="$(cat "$wd/brain")"; [ -n "$brain" ] || brain=null
  local tampered; tampered="$(cat "$wd/tamper")"; [ "$tampered" = true ] || tampered=false
  local hookspaths; hookspaths="$(cat "$wd/hooks")"
  local prefs; prefs="$(cat "$wd/prefs")"
  local agent_reads=""
  [ -f "$DOTFILES_ACCESS_LOG" ] && agent_reads="$(awk -F'\t' -v s="$(date +%Y-%m-%d)" 'substr($1, 1, 10) == s && $3 != "humain" { n[$3 "\t" $2]++ }
    END { for (k in n) print k "\t" n[k] }' "$DOTFILES_ACCESS_LOG" | sort)"
  rm -rf "$wd"
  # Dernier export (rappel au-delà de EXPORT_REMIND_DAYS jours) : date, fichier, chiffré ou non
  local exp_last="" exp_days="null"
  [ -f "$EXPORT_LAST" ] && IFS="$(printf '\t')" read -r exp_last _ _ < "$EXPORT_LAST"
  if [ -n "$exp_last" ] && exp_days="$(days_until "$exp_last" 2>/dev/null)"; then exp_days="$(( - exp_days ))"; else exp_days=null; fi
  behind="$(repo_behind)"; news="[]"
  [ "${behind:-0}" -gt 0 ] 2>/dev/null && news="$(news_between HEAD "origin/$DOTFILES_BRANCH" | sed -n 's/^- //p' | head -5 | jq -Rn '[inputs]')"
  if printf '%s\n' "$tokens" | cut -f3 | grep -qx expired; then level=alert
  elif [ -n "$missing$undecl$hookspaths$prefs" ] || [ "$tampered" = true ] || printf '%s\n' "$tokens" | cut -f3 | grep -qx soon \
       || printf '%s' "$brain" | jq -e '. != null and ((.sync.conflicts > 0) or (.sync.last_sync_ok == false) or (.review.status? == "échec") or ([.casquettes[].missing_secrets | length] | add // 0) > 0)' >/dev/null 2>&1; then level=warn; fi
  mkdir -p "$DOTFILES_STATE_DIR"
  tmp="$(mktemp "$DOTFILES_STATE_DIR/.status.XXXXXX")"
  tsv_json() { # tsv_json "clé1 clé2…" < TSV → tableau d'objets
    jq -Rn --arg k "$1" '[inputs | select(length > 0) | split("\t") as $v | ($k | split(" ")) as $ks
      | reduce range(0; $ks | length) as $i ({}; .[$ks[$i]] = ($v[$i] // ""))]'
  }
  # Autres Macs suivis (ADR 0014) : écarts avec chacun
  local machines="[]" mst mt
  if machines_enabled; then
    mst="$(mktemp)"; config_state > "$mst"
    machines="$(machines_others | while IFS="$(printf '\t')" read -r mn mf; do
        mt="$(mktemp)"; machine_file_state "$mf" > "$mt"
        state_diff "$mst" "$mt" | awk -F'\t' -v n="$mn" -v dt="$(sed -n '1s/.*(\([0-9-]*\)).*/\1/p' "$mf")" \
          '{ c[$1]++ } END { printf "%s\t%s\t%d\t%d\t%d\n", n, dt, c["+"], c["−"], c["≠"] }'
        rm -f "$mt"
      done | tsv_json "name date ici labas differe" | jq 'map(.ici |= tonumber | .labas |= tonumber | .differe |= tonumber)')"
    rm -f "$mst"
  fi
  jq -n \
    --argjson machines "${machines:-[]}" \
    --arg level "$level" --arg date "$(date +%Y-%m-%dT%H:%M:%S%z)" --argjson epoch "$(date +%s)" \
    --argjson brew "$have_brew" --argjson brew_kb "${brew_kb:-0}" \
    --argjson missing "$(printf '%s\n' "$missing" | tsv_json "source name origin")" \
    --argjson undeclared "$(printf '%s\n' "$undecl" | tsv_json "source name")" \
    --argjson orphans "$(printf '%s\n' "$orphans" | tsv_json "name")" \
    --argjson oused "$(printf '%s\n' "$oused" | tsv_json "name used_by")" \
    --argjson prune "$(printf '%s\n' "$prune" | tsv_json "version kb" | jq 'map(.kb |= (tonumber? // 0))')" \
    --argjson outdated "$(printf '%s\n' "$outdated" | tsv_json "name")" \
    --argjson caches "$(printf '%s\n' "$caches" | tsv_json "name kb path" | jq 'map(.kb |= tonumber)')" \
    --argjson tokens "$(printf '%s\n' "$tokens" | tsv_json "name expires state days renew" | jq 'map(.days |= (tonumber? // null) | .renew |= (. == "1"))')" \
    --argjson declared "$( { socle_entries; toml_apps; } | grep -c .)" \
    --argjson ignored "$(toml_ignored | awk -F'\t' '$1 != "residu"' | grep -c .)" \
    --argjson resid "$(printf '%s\n' "$resid" | tsv_json "kind path id kb" | jq 'map(.kb |= (tonumber? // 0))')" \
    --argjson startup "$(printf '%s\n' "$startup" | tsv_json "label kind owner program")" \
    --argjson brain "$brain" --argjson cockpit "$cockpit" --argjson behind "${behind:-null}" --argjson news "${news:-[]}" --arg dv "$(dotfiles_version)" --arg rv "$(repo_version)" \
    --arg exp_last "$exp_last" --argjson exp_days "$exp_days" --argjson remind "$EXPORT_REMIND_DAYS" --argjson tampered "$tampered" --arg suspended "$(cut -c1-7 "$UPDATE_SUSPENDED" 2>/dev/null)" \
    --argjson hooks_local "$(printf '%s\n' "$hookspaths" | tsv_json "repo path")" \
    --argjson prefs "$(printf '%s\n' "$prefs" | tsv_json "name want have")" --argjson prefs_declared "$(prefs_declared | grep -c .)" \
    --argjson agent_reads "$(printf '%s\n' "$agent_reads" | tsv_json "who name n" | jq 'map(.n |= (tonumber? // 0)) | sort_by(-.n)')" \
    '{level: $level, generated: $date, epoch: $epoch, homebrew: ($brew == 1),
      packages: {declared: $declared, ignored: $ignored, missing: $missing, undeclared: $undeclared, orphans: ($orphans | map(.name)), orphans_used: $oused},
      tokens: $tokens, residues: $resid, startup: $startup, brain: $brain, cockpit: $cockpit, hooks_local: $hooks_local, agent_reads: $agent_reads,
      prefs: {declared: $prefs_declared, drift: $prefs}, machines: $machines,
      export: {last: (if $exp_last == "" then null else $exp_last end), days: $exp_days, remind: (($exp_days // 9999) > $remind)},
      space: {brew_cleanup_kb: $brew_kb, caches: $caches, mise_prune: $prune,
              total_kb: ($brew_kb + ($caches | map(.kb) | add // 0) + ($prune | map(.kb) | add // 0))},
      updates: {brew: ($outdated | map(.name)),
                dotfiles: {behind: $behind, news: $news, installed: $dv, repo: $rv, pending_apply: ($rv != "" and $dv != $rv), modified: $tampered, suspended: $suspended}}}' > "$tmp" && mv "$tmp" "$DOTFILES_STATUS_CACHE"
}

# Rien n'a changé sur le Mac : seule la rubrique dotfiles du cache est à rafraîchir (pas de recalcul complet)
status_mark_dotfiles_current() {
  [ -f "$DOTFILES_STATUS_CACHE" ] || return 0
  local tmp; tmp="$(mktemp "$DOTFILES_STATE_DIR/.status.XXXXXX")" || return 0
  jq --arg dv "$(dotfiles_version)" --arg rv "$(repo_version)" \
    '.updates.dotfiles += {behind: 0, news: [], installed: $dv, repo: $rv, pending_apply: false, suspended: ""}' \
    "$DOTFILES_STATUS_CACHE" > "$tmp" 2>/dev/null && mv "$tmp" "$DOTFILES_STATUS_CACHE" || rm -f "$tmp"
  return 0
}

status_render() { # status_render FICHIER_JSON
  jq -r --arg B "$C_B" --arg D "$C_D" --arg G "$C_G" --arg Y "$C_Y" --arg R "$C_R" --arg C "$C_C" --arg Z "$C_Z" '
    def pad(n): . + (" " * ([n - length, 1] | max));
    def lpad(n): (" " * ([n - length, 0] | max)) + .;
    def pl(n; s; p): "\(n) \(if n > 1 then p else s end)";
    def kb: if . >= 1048576 then "\((. / 1048576 * 10 | floor) / 10 | tostring | sub("\\."; ",")) Go"
            elif . >= 1024 then "\(. / 1024 | floor) Mo" else "\(.) Ko" end;
    def good(t): "    \($G)✓\($Z) \(t)";
    def bad(t):  "    \($Y)⚠\($Z) \(t)";
    def ugly(t): "    \($R)✗\($Z) \(t)";
    def note(t): "    \($D)\(t)\($Z)";
    def hint(t): "      \($D)→\($Z) \($B)\(t)\($Z)";
    def title(t; right): "", "  \($B)\($C)\(t)\($Z)" + (if right == "" then "" else "  \($D)\(right)\($Z)" end);
    # Noms en grille : 4 colonnes alignées
    def grid: ((map(length) | max) + 3) as $w | (if $w > 24 then 2 else 4 end) as $n
              | [range(0; length; $n) as $i | .[$i:$i + $n] | map(pad($w)) | join("") | sub(" +$"; "")]
              | .[] | "      " + .;
    def when(d): if d == null then "" elif d == 0 then "aujourd’hui" elif d > 0 then "dans \(pl(d; "jour"; "jours"))"
                 else "depuis \(pl(-d; "jour"; "jours"))" end;
    def frdate: (.[8:10]) + "/" + (.[5:7]) + "/" + (.[0:4]);
    def ddmm: if (. // "") | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$") then " (" + .[8:10] + "/" + .[5:7] + ")" else "" end;
    (.tokens | map(.name | length) | max // 0) as $tw |

    "  \($B)État du Mac\($Z)  \($D)\(.generated[8:10])/\(.generated[5:7]) à \(.generated[11:16])\($Z)",

    title("Paquets"; if .homebrew then pl(.packages.declared; "outil déclaré"; "outils déclarés") else "" end),
    ( if .homebrew | not then bad("Homebrew absent : rubrique ignorée") else
      ( .packages.missing | if length == 0 then good("Tout ce que tu as déclaré est installé") else
          bad("\(pl(length; "outil déclaré absent"; "outils déclarés absents"))"),
          (.[] | "      \(.name | pad(30))\($D)\(.origin)\($Z)"), hint("dotfiles app sync") end ),
      ( .packages.undeclared | if length == 0 then good("Rien d’installé hors catalogue") else
          bad("\(pl(length; "outil installé"; "outils installés")) hors catalogue"),
          (map(if .source == "brew" or .source == "cask" then .name
               else "\(.name) (\(if .source == "npmg" then "npm -g" else .source end))" end) | grid),
          hint("dotfiles clean  (supprimer, adopter ou ignorer)") end ),
      ( (.packages.orphans_used // []) as $used
        | .packages.orphans | if length == 0 then good("Aucune dépendance orpheline") else
          note("· \(pl(length; "dépendance orpheline"; "dépendances orphelines")) (du ménage, pas une dérive)"),
          ([.[] | . as $o | ($used | map(select(.name == $o)) | .[0].used_by) as $u
             | if $u then "\($o) (utilisée par \($u))" else $o end] | grid),
          (if ($used | length) > 0 then hint("dotfiles clean  (garde celles qu’utilisent tes langages mise)") else hint("dotfiles clean") end) end ),
      ( .packages.ignored | if . > 0 then note("· \(pl(.; "outil ignoré"; "outils ignorés")) (dotfiles app unignore)") else empty end )
      end ),

    ( (.prefs // {declared: 0, drift: []}) as $p | if $p.declared == 0 then empty else
        title("Réglages macOS"; pl($p.declared; "réglage déclaré"; "réglages déclarés")),
        ( if ($p.drift | length) == 0 then good("Conformes à ce que tu as déclaré")
          else bad("\(pl($p.drift | length; "réglage diffère"; "réglages diffèrent"))"),
               ($p.drift[] | "      \(.name | pad(22))\($D)voulu \(.want), actuel \(.have)\($Z)"),
               hint("dotfiles clean  (remettre ou adopter)") end ) end ),

    title("Jetons"; ""),
    ( .tokens | if length == 0 then note("Aucun jeton enregistré") else
        ( map(select(.state == "expired")) | .[] |
            ugly("\(.name | pad($tw + 2))\($R)\("expiré \(when(.days))\(.expires | ddmm)" | pad(32))\($Z)\($B)secret set \(.name)\($Z)") ),
        ( map(select(.state == "soon")) | .[] |
            bad("\(.name | pad($tw + 2))\($Y)\("expire \(when(.days))\(.expires | ddmm)" | pad(32))\($Z)\($B)secret set \(.name)\($Z)") ),
        ( map(select(.state == "ok")) | if length == 0 then empty else
            good("\(pl(length; "jeton valide"; "jetons valides"))  \($D)\(map(.name) | join(", "))\($Z)") end ),
        ( map(select(.state == "none")) | if length == 0 then empty else
            note("· sans date d’expiration : \(map(.name) | join(", "))") end )
      end ),
    ( (.agent_reads // []) as $a | if ($a | length) == 0 then empty else
        note("· lus par des agents aujourd’hui : \($a | map("\(.who) → \(.name) ×\(.n)") | join(", "))  (secret journal)") end ),
    ( (.hooks_local // []) as $h | if ($h | length) == 0 then empty else
        bad("gitleaks inactif dans \(pl($h | length; "dépôt"; "dépôts")) (core.hooksPath local)  \($D)\($h | map(.repo | split("/") | last) | join(", "))\($Z)"),
        hint("dotfiles doctor") end ),

    ( .space as $s | title("Espace récupérable"; if $s.total_kb > 0 then ($s.total_kb | kb) else "" end),
      ( if $s.total_kb == 0 then good("Rien à récupérer") else
          ( [ (if $s.brew_cleanup_kb > 0 then {n: "Homebrew", k: $s.brew_cleanup_kb, c: "brew cleanup"} else empty end),
              ($s.caches[] | {n: .name, k: .kb, c: ({npm: "npm cache clean --force", yarn: "yarn cache clean",
                                                    "yarn-berry": "dotfiles clean", pnpm: "pnpm store prune (au plus)",
                                                    corepack: "dotfiles clean", pip: "pip cache purge", cargo: "dotfiles clean"}[.name] // "")}),
              (($s.mise_prune // []) as $p | if ($p | length) > 0 then
                 {n: "mise", k: ($p | map(.kb) | add), c: "mise prune : \($p | map(.version) | join(", "))"} else empty end) ]
            | sort_by(-.k) | .[] | "    \(.n | pad(10))\(.k | kb | lpad(8))   \($D)\(.c)\($Z)" )
        end ) ),

    ( (.residues // []) as $r | title("Restes d’apps"; if ($r | length) > 0 then "\($r | map(.kb) | add | kb)" else "" end),
      ( if ($r | length) == 0 then good("Aucun reste d’app désinstallée")
        else note("· \(pl($r | length; "dossier ou agent sans app installée"; "dossiers ou agents sans app installée")) (détection par identifiant : à vérifier)"),
             ($r | sort_by(-.kb) | .[:8] | .[] | "      \(.id | pad(40))\($D)\(.kind)  \(.kb | kb)\($Z)"),
             (if ($r | length) > 8 then note("      … et \(($r | length) - 8) autres") else empty end),
             hint("dotfiles clean  (Corbeille, ou ignorer)") end ) ),

    ( (.machines // []) as $m | if ($m | length) == 0 then empty else
        title("Autres Macs"; ""),
        ( $m[] | if (.ici + .labas + .differe) == 0 then good("\(.name) (\(.date)) : même config")
                 else note("· \(.name) (\(.date)) : \(.labas) seulement là-bas, \(.ici) seulement ici, \(.differe) différents"), hint("dotfiles compare \(.name)") end ) end ),

    ( (.export // null) as $e | if $e == null then empty else
        title("Sauvegarde"; ""),
        ( if $e.last == null then note("· Aucun export de ta config sur ce Mac"), hint("dotfiles export --chiffre  (à ranger hors du Mac)")
          elif $e.remind then bad("Dernier export il y a \($e.days) jours (\($e.last))"), hint("dotfiles export --chiffre")
          else good("Dernier export il y a \(pl($e.days; "jour"; "jours")) (\($e.last))") end ) end ),

    ( (.startup // []) as $a | if ($a | length) == 0 then empty else
        title("Au démarrage de la session"; ""),
        note("· \(pl($a | length; "agent de lancement"; "agents de lancement")) : \([$a | group_by(.kind)[] | "\(length) \(.[0].kind)"] | join(", "))"),
        ($a | map(select(.kind == "inconnu")) | .[:8][] | "      \(.label | pad(40))\($D)inconnu · \(.program)\($Z)"),
        (if ($a | map(select(.kind == "orphelin")) | length) > 0 then hint("dotfiles clean  (agents dont le programme n’existe plus)") else empty end) end ),

    ( (.brain // null) as $b | if $b == null then empty else
        title("Brain"; ""),
        ( if ($b.cloned | not) then bad("Dépôt de contexte pas cloné"), hint("dotfiles brain init") else
            ( if $b.local == true then note("· mode local : ni sauvegarde ni partage entre tes Mac (dotfiles brain remote <adresse>)") else empty end ),
            ( if $b.sync.conflicts > 0 then ugly("\(pl($b.sync.conflicts; "fichier"; "fichiers")) en conflit"), hint("dotfiles brain status") else empty end ),
            ( if $b.sync.last_sync_ok == false then bad("Dernière synchronisation échouée"), hint("dotfiles brain sync") else empty end ),
            ( if $b.review.status? == "échec" then bad("Dernière revue échouée : \($b.review.error)"), hint("dotfiles brain status") else empty end ),
            ( if $b.sync.behind > 0 then bad("\(pl($b.sync.behind; "commit"; "commits")) à récupérer"), hint("dotfiles brain sync") else empty end ),
            ( if $b.sync.ahead > 0 or $b.sync.dirty > 0 then note("· à pousser : \(pl($b.sync.ahead; "commit"; "commits")), \(pl($b.sync.dirty; "modification locale"; "modifications locales")) (dotfiles brain sync)") else empty end ),
            ( ($b.proposals.branches + $b.proposals.inbox) as $p | if $p > 0 then
                bad("\(pl($p; "proposition"; "propositions")) de la revue à relire  \($D)(\(pl($b.proposals.branches; "branche"; "branches")), \(pl($b.proposals.inbox; "note"; "notes")) d’inbox)\($Z)"),
                  hint(if (.cockpit // false) then "dotfiles cockpit relire" else "dotfiles brain merge" end) else empty end ),
            ( if $b.sync.conflicts == 0 and $b.sync.last_sync_ok != false and $b.sync.behind == 0 and ($b.proposals.branches + $b.proposals.inbox) == 0
              then good("Contexte synchronisé, rien à relire") else empty end )
          end ),
        ( $b.casquettes[]? | if .present | not then bad("\(.name) : trousseau absent"), hint("secret init \(.name)")
            elif (.missing_secrets | length) > 0 then bad("\(.name) : \(.missing_secrets | join(", ")) à enregistrer"), hint("secret set \(.missing_secrets[0])")
            else good("\(.name) : trousseau présent, secrets en place") end )
      end ),

    ( .updates.brew as $u | (.updates.dotfiles // {}) as $d | title("Mises à jour"; if ($u | length) > 0 then pl($u | length; "paquet"; "paquets") else "" end),
      ( if ($d.suspended // "") != "" then bad("dotfiles : version précédente active, mises à jour suspendues  \($D)(\($d.suspended) écartée)\($Z)"), hint("dotfiles update  (pour reprendre)")
        elif ($d.behind // 0) > 0 then bad("dotfiles : \(pl($d.behind; "nouveauté"; "nouveautés")) sur le dépôt"), hint("dotfiles update")
        elif $d.pending_apply == true then bad("dotfiles : dépôt à jour, pas encore appliqué"), hint("dotfiles update")
        else empty end ),
      ( if $d.modified == true then bad("dotfiles : commandes ou bibliothèque différentes du dépôt (à la main, par un agent ?)"),
          hint("chezmoi diff ~/.local/bin ~/.local/lib/dotfiles, puis chezmoi apply") else empty end ),
      ( if ($u | length) == 0 then good("Paquets à jour") else ($u | grid), hint("dotfiles upgrade") end ) ),

    empty
  ' "$1"
}

# verdict TEXTE_RENDU : la dernière ligne de status et de doctor, la même pour les deux.
# Compte les lignes ✗ (à traiter) et ⚠ (à regarder) du rendu.
verdict() {
  local plain nx nw
  plain="$(printf '%s\n' "$1" | sed $'s/\033\\[[0-9;]*m//g')"
  nx="$(printf '%s\n' "$plain" | grep -c '^ *✗')"; nw="$(printf '%s\n' "$plain" | grep -c '^ *⚠')"
  printf '\n'
  if [ "$nx" -gt 0 ]; then printf '  %s%s✗ %s à traiter%s%s\n' "$C_R" "$C_B" "$(pl "$nx" point points)" \
    "$([ "$nw" -gt 0 ] && printf ', %s à regarder' "$(pl "$nw" autre autres)")" "$C_Z"
  elif [ "$nw" -gt 0 ]; then printf '  %s%s⚠ %s à regarder%s\n' "$C_Y" "$C_B" "$(pl "$nw" point points)" "$C_Z"
  else printf '  %s%s✓ Rien à faire%s\n' "$C_G" "$C_B" "$C_Z"; fi
}

cmd_status() {
  local json=0 cached=0 max_age=60 check=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --json) json=1 ;;
      --check) check=1 ;;
      --cached) cached=1 ;;
      --max-age) need_arg "$1" "$@"; max_age="$2"; shift ;;
      *) die "Option inconnue : $1" ;;
    esac
    shift
  done
  case "$max_age" in ''|*[!0-9]*) die "--max-age attend un nombre de minutes" ;; esac
  command -v jq >/dev/null 2>&1 || die "jq est requis (brew install jq)"
  local age=999999
  if [ -f "$DOTFILES_STATUS_CACHE" ]; then
    age=$(( ( $(date +%s) - $(jq -r '.epoch // 0' "$DOTFILES_STATUS_CACHE" 2>/dev/null || echo 0) ) / 60 ))
  fi
  if [ $cached = 0 ] || [ "$age" -ge "$max_age" ]; then
    local live=0; [ $json = 0 ] && color_on 1 && live=1
    [ $live = 1 ] && printf '  %sAnalyse du Mac…%s\r' "$C_D" "$C_Z"
    status_compute || die "Calcul de l'état impossible"
    menubar_ping
    [ $live = 1 ] && printf '\033[K'
    :
  fi
  # --check : code de sortie 0 rien à faire, 2 des points à regarder ou à traiter (1 : erreur)
  local rc=0; [ $check = 1 ] && [ "$(jq -r .level "$DOTFILES_STATUS_CACHE")" != ok ] && rc=2
  if [ $json = 1 ]; then cat "$DOTFILES_STATUS_CACHE"; return $rc; fi
  local out; out="$(status_render "$DOTFILES_STATUS_CACHE")"
  printf '%s\n' "$out"
  verdict "$out"
  printf '  %sstatus décrit ce Mac ; pour vérifier dotfiles lui-même (jetons acceptés en ligne, signature, assistants) : dotfiles doctor%s\n' "$C_D" "$C_Z"
  return $rc
}

# ── Nettoyage (dotfiles clean) ───────────────────────────────────────────────
# Vide un cache d'outil : sa propre commande si elle existe, sinon le contenu du dossier
# (ce sont des caches connus, retéléchargés à la demande).
clean_cache() { # clean_cache NOM CHEMIN
  local name="$1" path="$2"
  case "$name" in
    npm)  command -v npm  >/dev/null 2>&1 && npm cache clean --force >/dev/null 2>&1 && return 0 ;;
    # yarn : le dossier, pas « yarn cache clean » (avec Yarn 2+, il ne vide que le cache du projet courant)
    pnpm) command -v pnpm >/dev/null 2>&1 && pnpm store prune >/dev/null 2>&1 && return 0 ;;
    pip)  { command -v pip3 >/dev/null 2>&1 && pip3 cache purge >/dev/null 2>&1; } && return 0 ;;
  esac
  case "$path" in "$HOME"/?*) ;; *) return 1 ;; esac      # garde-fou : jamais hors de $HOME
  [ -d "$path" ] || return 0
  find "$path" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
}

# Titre de section, comme dans status
clean_title() {
  printf '\n  %s%s%s%s' "$C_B" "$C_C" "$1" "$C_Z"
  [ -n "${2:-}" ] && printf '  %s%s%s' "$C_D" "$2" "$C_Z"
  printf '\n'
}
# Lignes alignées comme dans status (4 espaces)
clean_ok()   { printf '    %s✓%s %s\n' "$C_G" "$C_Z" "$*"; }
clean_item() { printf '    %s\n' "$*"; }

cmd_clean() {
  local dry=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run|-n) dry=1 ;;
      *) die "Option inconnue : $1" ;;
    esac
    shift
  done
  need_brew; ensure_config
  export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1
  local removed=0 adopted=0 ignored=0 freed=0 changed=0 found=0 trashed=0 rows src name ans err orphans kb path count kind
  exec 3<&0   # réponses lues sur le terminal (fd 3), listes lues sur stdin
  if [ $dry = 1 ]; then printf '  %sNettoyage du Mac%s  %saperçu : rien ne sera modifié%s\n' "$C_B" "$C_Z" "$C_D" "$C_Z"
  else printf '  %sNettoyage du Mac%s  %srien n’est supprimé sans ton accord%s\n' "$C_B" "$C_Z" "$C_D" "$C_Z"; fi

  # 1. Installés hors catalogue : supprimer, adopter, ignorer ou passer
  rows="$(undeclared)"
  count="$(printf '%s' "$rows" | grep -c .)"; found=$((found + count))
  clean_title "Installés hors catalogue" "$( [ "$count" -gt 0 ] && echo "$count")"
  if [ "$count" = 0 ]; then clean_ok "Rien d’installé hors catalogue"
  else
    [ $dry = 1 ] || info "    ${C_D}[s] supprimer  [a] adopter  [i] ignorer pour de bon  [p] passer${C_Z}"
    while IFS="$(printf '\t')" read -r src name; do
      [ -n "$name" ] || continue
      if [ $dry = 1 ]; then printf '    %s %s%s%s\n' "$name" "$C_D" "$(src_label "$src")" "$C_Z"; continue; fi
      printf '    %s %s(%s)%s ? [s/a/i/P] ' "$name" "$C_D" "$(src_label "$src")" "$C_Z"
      IFS= read -r ans <&3 || ans=p
      case "$ans" in
        s|S)
          if err="$(uninstall_any "$src" "$name")"; then ok "$name désinstallé"; removed=$((removed + 1))
          else warn "$name : désinstallation impossible ($(printf '%s' "$err" | tail -1))"; fi ;;
        a|A) adopt_one "$src" "$name"; adopted=$((adopted + 1)); changed=1 ;;
        i|I) toml_add_item ignored "$src" "$name"; ok "$name ignoré (dotfiles app unignore $name pour annuler)"; ignored=$((ignored + 1)) ;;
        *) printf '      %spassé%s\n' "$C_D" "$C_Z" ;;
      esac
    done <<ROWS_EOF
$rows
ROWS_EOF
  fi

  # 1 bis. Réglages macOS déclarés qui diffèrent (#217) : remettre la valeur voulue, ou adopter l'actuelle
  rows="$(prefs_drift)"
  if [ -n "$(prefs_declared)" ]; then
    count="$(printf '%s' "$rows" | grep -c .)"; found=$((found + count))
    clean_title "Réglages macOS" "$( [ "$count" -gt 0 ] && echo "$count")"
    if [ "$count" = 0 ]; then clean_ok "Conformes à ce que tu as déclaré"
    else
      [ $dry = 1 ] || info "    ${C_D}[r] remettre la valeur voulue  [a] adopter l'actuelle  [p] passer${C_Z}"
      local want have
      while IFS="$(printf '\t')" read -r name want have; do
        [ -n "$name" ] || continue
        if [ $dry = 1 ]; then printf '    %s %svoulu %s, actuel %s%s\n' "$name" "$C_D" "$want" "$have" "$C_Z"; continue; fi
        printf '    %s %s(voulu %s, actuel %s)%s ? [r/a/P] ' "$name" "$C_D" "$want" "$have" "$C_Z"
        IFS= read -r ans <&3 || ans=p
        case "$ans" in
          r|R) pref_write "$name" "$want" && ok "$name remis à $want" || warn "$name : écriture impossible" ;;
          a|A) if [ "$have" = "(défaut de macOS)" ]; then pref_cfg_set "$name"; else pref_cfg_set "$name" "$have"; fi
               ok "$name : la valeur actuelle est adoptée"; adopted=$((adopted + 1)) ;;
          *) printf '      %spassé%s\n' "$C_D" "$C_Z" ;;
        esac
      done <<PREFS_EOF
$rows
PREFS_EOF
    fi
  fi

  # 2. Dépendances orphelines, une par une (recalculées : une suppression peut en libérer)
  count="$(brew_orphans | grep -c .)"
  clean_title "Dépendances orphelines" "$( [ "$count" -gt 0 ] && echo "$count")"
  if [ "$count" = 0 ]; then clean_ok "Aucune dépendance orpheline"
  else
    review_orphans "$dry"
    found=$((found + ORPH_FOUND)); removed=$((removed + ORPH_REMOVED)); adopted=$((adopted + ORPH_KEPT))
    [ "$ORPH_KEPT" = 0 ] || changed=1
  fi

  # 3. Espace : Homebrew puis caches d'outils
  kb="$(brew_cleanup_kb)"
  local prune; prune="$(mise_prunable)"
  rows="$( { [ "${kb:-0}" -gt 0 ] && printf 'Homebrew\t%s\t\n' "$kb"; tool_caches
             [ -n "$prune" ] && printf 'mise\t%s\t\n' "$(printf '%s\n' "$prune" | awk -F'\t' '{ s += $2 } END { print s + 0 }')"; } )"
  count="$(printf '%s' "$rows" | grep -c .)"; found=$((found + count))
  clean_title "Espace récupérable" "$( [ "$count" -gt 0 ] && human_kb "$(printf '%s\n' "$rows" | awk -F'\t' '{ s += $2 } END { print s + 0 }')")"
  if [ "$count" = 0 ]; then clean_ok "Rien à récupérer"
  else
    while IFS="$(printf '\t')" read -r name kb path; do
      [ -n "$name" ] || continue
      if [ "$name" = mise ]; then
        printf '    %smise : versions qu’aucun projet connu n’utilise : %s%s\n' "$C_D" "$(printf '%s\n' "$prune" | cut -f1 | paste -sd, - | sed 's/,/, /g')" "$C_Z"
      fi
      if [ $dry = 1 ]; then printf '    %-10s %8s\n' "$name" "$(human_kb "$kb")"; continue; fi
      if ask_yn "    $(printf '%-10s %8s' "$name" "$(human_kb "$kb")") — $( [ "$name" = mise ] && echo "supprimer ces versions" || echo vider) ?" o <&3; then
        if [ "$name" = Homebrew ]; then brew cleanup >/dev/null 2>&1 && ok "Homebrew nettoyé" && freed=$((freed + kb)) || warn "brew cleanup a échoué"
        elif [ "$name" = mise ]; then mise prune --yes >/dev/null 2>&1 && ok "Anciennes versions retirées (réinstallées au besoin : mise install)" && freed=$((freed + kb)) || warn "mise prune a échoué"
        else clean_cache "$name" "$path" && ok "Cache $name vidé" && freed=$((freed + kb)) || warn "Cache $name : échec"; fi
      fi
    done <<ROWS_EOF
$rows
ROWS_EOF
  fi

  # 4. Restes d'apps : Corbeille, jamais de suppression directe
  rows="$(residues)"
  count="$(printf '%s' "$rows" | grep -c .)"; found=$((found + count))
  clean_title "Restes d’apps" "$( [ "$count" -gt 0 ] && echo "$count")"
  if [ "$count" = 0 ]; then clean_ok "Aucun reste d’app désinstallée"
  else
    [ $dry = 1 ] || info "    ${C_D}[c] mettre à la Corbeille  [i] ignorer pour de bon  [p] passer  (détection par identifiant : vérifie avant)${C_Z}"
    while IFS="$(printf '\t')" read -r kind path name kb; do
      [ -n "$path" ] || continue
      if [ $dry = 1 ]; then printf '    %s %s%s · %s%s\n' "$name" "$C_D" "$kind" "$(human_kb "$kb")" "$C_Z"; continue; fi
      printf '    %s %s(%s · %s)%s ? [c/i/P] ' "$name" "$C_D" "$kind" "$(human_kb "$kb")" "$C_Z"
      IFS= read -r ans <&3 || ans=p
      case "$ans" in
        c|C) if trash_residue "$kind" "$path"; then ok "$name à la Corbeille"; trashed=$((trashed + 1)); freed=$((freed + kb))
             else warn "$name : impossible à déplacer"; fi ;;
        i|I) toml_add_item ignored residu "$kind/$(basename "$path")"; ok "$name ignoré (dotfiles app unignore $kind/$(basename "$path") pour annuler)"; ignored=$((ignored + 1)) ;;
        *) printf '      %spassé%s\n' "$C_D" "$C_Z" ;;
      esac
    done <<ROWS_EOF
$rows
ROWS_EOF
  fi

  # 5. Déclarés absents : proposer de les installer
  rows="$(declared_missing)"
  count="$(printf '%s' "$rows" | grep -c .)"; found=$((found + count))
  if [ "$count" -gt 0 ]; then
    clean_title "Déclarés mais absents" "$count"
    printf '      %s\n' "$(printf '%s\n' "$rows" | cut -f2 | tr '\n' ' ' | sed 's/ $//; s/ / · /g')"
    if [ $dry = 0 ] && ask_yn "    Les installer maintenant ?" o <&3; then cmd_app_sync >/dev/null 2>&1 && ok "Installés" || warn "dotfiles app sync a échoué"; fi
  fi
  exec 3<&-

  [ $changed = 1 ] && dotfiles_apply >/dev/null
  if [ $dry = 1 ]; then
    if [ "$found" = 0 ]; then
      printf '\n  %s%s✓ Rien à nettoyer%s\n' "$C_G" "$C_B" "$C_Z"
    else printf '\n  %s→ dotfiles clean pour choisir quoi faire de chaque élément%s\n' "$C_D" "$C_Z"; fi
    return 0
  fi
  status_compute >/dev/null 2>&1 || true; menubar_ping   # met à jour l'état (barre des menus)
  printf '\n  %s%s✓ Terminé%s  %s%s · %s · %s%s%s\n' "$C_G" "$C_B" "$C_Z" "$C_D" \
    "$(pl $((removed + trashed)) supprimé supprimés)" "$(pl "$adopted" adopté adoptés)" "$(pl "$ignored" ignoré ignorés)" "$( [ "$freed" -gt 0 ] && printf ' · %s libérés' "$(human_kb "$freed")")" "$C_Z"
}

# Ignorer / ne plus ignorer un outil installé hors catalogue
cmd_app_ignore() {
  parse_app_args "$@"; need_brew; ensure_config
  local name="$APP_NAME" src="$APP_SRC"
  [ -n "$name" ] || die "Usage : dotfiles app ignore <nom> [--cask|--formula]"
  if [ -z "$src" ]; then
    src="$(undeclared | awk -F'\t' -v n="$name" '$2 == n { print $1; exit }')"
    [ -n "$src" ] || { if is_installed cask "$name" && ! is_installed brew "$name"; then src=cask; else src=brew; fi; }
  fi
  [ "$src" = npmg ] || valid_app_for "$src" "$name" || die "Nom invalide : $name"
  toml_ignored | in_list "$src" "$name" && die "$name est déjà ignoré"
  is_declared "$src" "$name" && die "$name est au catalogue : rien à ignorer"
  toml_add_item ignored "$src" "$name"; ok "$name ne sera plus signalé"
}
cmd_app_unignore() {
  parse_app_args "$@"; ensure_config
  local name="$APP_NAME" src="$APP_SRC" found
  [ -n "$name" ] || die "Usage : dotfiles app unignore <nom>"
  [ -n "$src" ] || src="$(toml_ignored | awk -F'\t' -v n="$name" '$2 == n { print $1; exit }')"
  [ -n "$src" ] && toml_ignored | in_list "$src" "$name" || die "$name n'est pas dans la liste des ignorés"
  toml_remove_item ignored "$src" "$name"; ok "$name sera de nouveau signalé s'il est installé hors catalogue"
}

# ── dotfiles ici (#215) : tout ce qui s'applique au dossier courant, en lecture seule ──
# Réunit which, ia et casquette list. Le trousseau n'est qu'interrogé sur son état (jamais lu) :
# aucune invite de macOS, même verrouillé.
cmd_ici() {
  local json=0 check=0 a casq="" sym="" col="" conns="" proj="" fiche="" kc kcst="" acc="" atype="" ahost="" alogin="" aemail="" asign="" aagent=""
  local ia="" svc="" langs="" warns=0 bj
  for a in "$@"; do case "$a" in --json) json=1 ;; --check) check=1 ;; *) die "Usage : dotfiles ici [--json] [--check]" ;; esac; done
  # Casquette, apparence, connecteurs, fiche (module brain)
  if brain_enabled && casquettes_active && bj="$(brain_casq_run ici 2>/dev/null)"; then
    casq="$(printf '%s' "$bj" | jq -r .casquette)"; sym="$(printf '%s' "$bj" | jq -r .symbole)"; col="$(printf '%s' "$bj" | jq -r .couleur)"
    conns="$(printf '%s' "$bj" | jq -r '.connecteurs | join(", ")')"; proj="$(printf '%s' "$bj" | jq -r .projet)"; fiche="$(printf '%s' "$bj" | jq -r .fiche)"
    kc="$(kc_file "$casq")"
  else kc="$DOTFILES_KEYCHAIN"; fi
  if ! kc_exists "$kc"; then kcst=absent
  else kc_is_locked "$kc"; case $? in 0) kcst=verrouille ;; 1) kcst=ouvert ;; *) kcst=inconnu ;; esac; fi
  # Git
  if a="$(resolve_account)"; then
    acc="$(printf '%s' "$a" | cut -f1)"; atype="$(printf '%s' "$a" | cut -f2)"; ahost="$(printf '%s' "$a" | cut -f3)"; alogin="$(printf '%s' "$a" | cut -f4)"
    aemail="$(account_field "$acc" 5)"; asign="$(account_field "$acc" 12)"; aagent=""; account_has_agent "$acc" && aagent="$acc$AGENT_SUFFIX"
  fi
  # IA, jetons fournis aux commandes, langages
  ia="$(gateway_resolve claude-code 2>/dev/null)" || ia=""
  svc="$(awk -F'\t' -v cwd="$(pwd -P 2>/dev/null || pwd)" '$2 == "service" && ($5 == "" || cwd == $5 || index(cwd, $5 "/") == 1) { printf "%s%s → %s", (n++ ? " · " : ""), $3, $4 }' "$DOTFILES_ACCOUNTS_TSV" 2>/dev/null)"
  command -v mise >/dev/null 2>&1 && langs="$(mise current 2>/dev/null | awk 'NF >= 2 { printf "%s%s %s", (n++ ? " · " : ""), $1, $2 }')"
  [ "$kcst" != verrouille ] || warns=$((warns + 1))
  [ -z "$acc" ] || [ -n "$aagent" ] || warns=$((warns + 1))
  if [ $json = 1 ]; then
    jq -n --arg casq "$casq" --arg sym "$sym" --arg col "$col" --arg kc "${kc%.keychain-db}" --arg kcst "$kcst" \
      --arg acc "$acc" --arg type "$atype" --arg host "$ahost" --arg login "$alogin" --arg email "$aemail" --arg sign "$asign" --arg agent "$aagent" \
      --arg ia "$ia" --arg ia_type "$( [ -z "$ia" ] || gateway_type "$ia")" --arg conns "$conns" --arg svc "$svc" --arg langs "$langs" --arg proj "$proj" --arg fiche "$fiche" '
      {casquette: (if $casq == "" then null else {name: $casq, symbole: $sym, couleur: $col} end),
       trousseau: {name: $kc, state: $kcst},
       git: (if $acc == "" then null else {account: $acc, type: $type, host: $host, login: $login, email: $email, signed: ($sign == "on"), agent_token: (if $agent == "" then null else $agent end)} end),
       ia: (if $ia == "" then null else {account: $ia, type: $ia_type} end),
       connecteurs: ($conns | split(", ") | map(select(. != ""))), services: $svc, langages: $langs,
       projet: $proj, fiche: (if $fiche == "" then null else $fiche end)}'
    [ $check = 1 ] && [ $warns -gt 0 ] && return 2; return 0
  fi
  printf '  %s%sIci%s  %s%s%s\n' "$C_B" "$C_C" "$C_Z" "$C_D" "$(pwd)" "$C_Z"
  if [ -n "$casq" ]; then
    local ansi; case "$col" in bleu) ansi=34 ;; violet) ansi=35 ;; cyan-vif) ansi=96 ;; laiton) ansi=33 ;; bleu-vif) ansi=94 ;; violet-vif) ansi=95 ;; cyan) ansi=36 ;; *) ansi=37 ;; esac
    if [ -n "$C_B" ]; then printf '\n  %sCasquette%s  \033[%s;1m%s %s%s\n' "$C_C" "$C_Z" "$ansi" "$sym" "$casq" "$C_Z"; else printf '\n  Casquette  %s %s\n' "$sym" "$casq"; fi
  else printf '\n  %sTrousseau%s\n' "$C_C" "$C_Z"; fi
  case "$kcst" in
    ouvert) ok "trousseau ${kc%.keychain-db} ouvert" ;;
    verrouille) warn "trousseau ${kc%.keychain-db} verrouillé → secret unlock" ;;
    absent) info "    ${C_D}trousseau ${kc%.keychain-db} pas encore créé (secret init)${C_Z}" ;;
    *) info "    ${C_D}trousseau ${kc%.keychain-db} : état inconnu${C_Z}" ;;
  esac
  if [ -n "$acc" ]; then
    printf '  %sGit%s  %s %s· %s%s\n' "$C_C" "$C_Z" "$acc" "$C_D" "${ahost:-github.com}" "$C_Z"
    info "    ${alogin}${aemail:+ · $aemail}"
    if [ "$asign" = on ]; then ok "commits signés (clé SSH du compte)"; fi
    if [ -n "$aagent" ]; then ok "les agents reçoivent leur propre jeton ($aagent, réduit)"
    else warn "les agents reçoivent le jeton complet → dotfiles account agent $acc"; fi
  else
    printf '  %sGit%s  aucun compte ici\n' "$C_C" "$C_Z"
    info "    ${C_D}git n'envoie aucun jeton dans ce dossier (sauf s'il n'y a qu'un compte de ce type)${C_Z}"
    git rev-parse --show-toplevel >/dev/null 2>&1 && info "    $(_hint "dépôt hors de tout compte → dotfiles move . <compte>" "$C_D" "$C_Z" "$C_B")"
  fi
  if [ -n "$ia" ]; then printf '  %sIA%s  %s %s· %s%s\n' "$C_C" "$C_Z" "$ia" "$C_D" "$(gateway_type "$ia")" "$C_Z"
  elif [ -n "$(toml_tools)" ]; then printf '  %sIA%s  %saucun compte autorisé ici (dotfiles ia)%s\n' "$C_C" "$C_Z" "$C_D" "$C_Z"; fi
  [ -z "$conns" ] || printf '  %sConnecteurs%s  %s\n' "$C_C" "$C_Z" "$conns"
  [ -z "$svc" ] || printf '  %sJetons fournis%s  %s\n' "$C_C" "$C_Z" "$svc"
  [ -z "$langs" ] || printf '  %sLangages%s  %s\n' "$C_C" "$C_Z" "$langs"
  [ -z "$proj" ] || printf '  %sContexte%s  %s\n' "$C_C" "$C_Z" "${fiche:-projet $proj, sans fiche}"
  [ $check = 1 ] && [ $warns -gt 0 ] && return 2; return 0
}
