#!/bin/bash
# Tests fonctionnels de bout en bout (Linux ou macOS), avec de faux Trousseau,
# chezmoi, curl et Homebrew : rien ne touche à ta vraie config.
#
# Organisation : des parcours (ce que fait l'utilisateur), et dans chacun des
# comportements observables. Un comportement = un `check` avec une ou plusieurs
# conditions : en cas d'échec, la condition fautive est affichée.
# Les invariants (config TOML valide, aucun jeton en clair sur disque) sont
# vérifiés automatiquement à la fin de chaque parcours.
#
#   tests/run.sh            tous les parcours : sept « Mac » indépendants (config, packages, update, brain, casquettes, cockpit, interface), en parallèle
#   SERIAL=1 tests/run.sh   l'un après l'autre (sortie en direct)
#   PART=config|packages|update|brain|casquettes|cockpit|interface tests/run.sh   une seule partie
#   KEEP=1 tests/run.sh     garde le HOME de test pour l'inspecter
#   TIMING=1 tests/run.sh   durée de chaque parcours, appels aux faux outils
#   TIMING=2 tests/run.sh   en plus, durée de chaque vérification (préparation comprise)
#   TRACE_FAIL=1 tests/run.sh   rejoue chaque condition en échec avec la trace de ses commandes
#   CI=1 tests/run.sh       une partie sautée (pas de zsh, de navigateur ou de vrai ssh-keygen) compte comme un échec
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd -P)"; export REPO

# ── Orchestration : les parties (config du Mac, packages, mises à jour de dotfiles, brain, casquettes, cockpit, interface) n'ont en commun que des comptes :
# chacune reçoit son propre Mac de test et tourne dans son processus. Ensemble, durée = celle de la plus longue.
PARTS="config packages update brain casquettes cockpit interface"
if [ -z "${PART:-}" ]; then
  O="$(mktemp -d)"; pids=""
  for p in $PARTS; do
    if [ -n "${SERIAL:-}" ]; then
      echo "══ $p"; PART=$p bash "$0" 2>&1 | tee "$O/$p.out"
    else
      PART=$p bash "$0" > "$O/$p.out" 2>&1 < /dev/null & pids="$pids $!"
    fi
  done
  if [ -z "${SERIAL:-}" ]; then
    # Rien n'est affiché en direct : un point de suivi toutes les 30 s
    alive() { for x in $pids; do kill -0 "$x" 2>/dev/null && return 0; done; return 1; }
    n=0; while alive; do
      sleep 1; n=$((n + 1))
      if [ $((n % 30)) = 0 ]; then
        printf '  … %ss :' "$n"; for p in $PARTS; do printf ' %s %s parcours' "$p" "$(grep -c '^── ' "$O/$p.out")"; done; echo
      fi
    done
    wait
    for p in $PARTS; do echo "══ $p"; grep -v '^@@' "$O/$p.out"; done
  fi
  tp=0; tj=0; tf=0; crashed=0
  for p in $PARTS; do
    r="$(grep '^@@RESULT' "$O/$p.out" | tail -1)"
    if [ -z "$r" ]; then echo "✗ La partie « $p » s'est arrêtée avant la fin (voir sa sortie ci-dessus)"; crashed=1; continue; fi
    set -- $r; tp=$((tp + $2)); tj=$((tj + $3)); tf=$((tf + $4))
  done
  echo; echo "Résultat : $tp comportements vérifiés en $tj parcours, $tf échec(s)"
  sed -n 's/^@@SKIP /  ⚠ non vérifié, /p' "$O"/*.out   # une partie sautée ne passe jamais sous silence
  skipped=0; [ -n "${CI:-}" ] && grep -q '^@@SKIP ' "$O"/*.out && { echo "✗ CI : une partie sautée compte comme un échec"; skipped=1; }
  [ "${KEEP:-0}" = 1 ] || rm -rf "$O"
  [ $tf = 0 ] && [ $crashed = 0 ] && [ $skipped = 0 ]; exit $?
fi

T="$(mktemp -d)"; REAL_HOME="$HOME"; export HOME="$T/home"; mkdir -p "$HOME"
# PATH fermé : seuls les faux outils et le système. Ce que le système n'a pas toujours (gpg, gitleaks, delta, et un
# Python 3.11 minimum pour tomllib) est lié un par un depuis le PATH de l'appelant, jamais le dossier entier : un vrai
# claude, opencode ou docker présent chez toi fausserait les parcours.
# Rien de ce que ta session a de personnel ne doit entrer : un GIT_ASKPASS (VS Code), un jeton GitHub ou AWS exporté
# répondraient à la place des faux outils, et pourraient même lire tes vrais secrets. Une config git passée par
# l'environnement (GIT_CONFIG_GLOBAL, GIT_CONFIG_COUNT et ses paires KEY_n/VALUE_n) changerait le comportement de git ; un XDG_CONFIG_HOME (posé par la CI) enverrait husky et d'autres outils hors du HOME de test.
for v in $(compgen -e | grep -E '^(GIT_ASKPASS|GIT_CONFIG_|XDG_|SSH_ASKPASS|SSH_AUTH_SOCK|VSCODE_GIT_|GH_|GITHUB_|GITLAB_|ANTHROPIC_|AWS_|OPENAI_|LITELLM_|CLAUDE_|CLAUDECODE$|DOTFILES_AGENT$|OPENCODE_|GCM_)'); do unset "$v"; done
CALLER_PATH="$PATH"; mkdir -p "$T/sysbin"
for b in gpg gpgconf gpg-agent gpg-connect-agent gitleaks delta; do
  p="$(PATH="$CALLER_PATH" command -v "$b" 2>/dev/null)" && ln -s "$p" "$T/sysbin/$b"
done
if ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
  # Jamais un shim de mise (il relirait la config de ton vrai HOME) : le vrai binaire
  py311=""
  for c in python3.14 python3.13 python3.12 python3.11; do
    p="$(PATH="$CALLER_PATH" command -v "$c" 2>/dev/null)"
    case "$p" in ""|*/shims/*) continue ;; esac
    py311="$p"; break
  done
  if [ -z "$py311" ] && command -v mise >/dev/null 2>&1; then
    d="$(HOME="$REAL_HOME" mise ls --installed --json python 2>/dev/null | jq -r '[.[] | select(.installed)] | last | .install_path // empty' 2>/dev/null)"
    [ -n "$d" ] && [ -x "$d/bin/python3" ] && py311="$d/bin/python3"
  fi
  [ -n "$py311" ] && "$py311" -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null \
    || { echo "Python 3.11 ou plus requis pour les tests (tomllib) : mise install python@3.13"; exit 2; }
  ln -s "$py311" "$T/sysbin/python3"
fi
export PATH="$REPO/tests/mock:$HOME/.local/bin:$T/sysbin:/usr/local/bin:/usr/bin:/bin" SECURITY_BIN="$REPO/tests/mock/security"
# Le système peut être BSD (macOS) ou GNU (Linux) : ces fonctions donnent aux tests le même résultat des deux côtés
wc() { command wc "$@" | sed 's/^ *//'; }                              # BSD ajoute des espaces avant le nombre
paste() { local l; for l; do :; done; if [ "$l" = - ] || [ -f "$l" ]; then command paste "$@"; else command paste "$@" -; fi; }   # BSD exige un fichier
sed_i() { if sed --version >/dev/null 2>&1; then sed -i "$@"; else sed -i '' "$@"; fi; }
date_plus() { local n="+$1"; n="${n#+-}"; [ "$n" = "${n#+}" ] && n="-$n"; date -v"$n"d +%F 2>/dev/null || date -d "$n days" +%F; }   # date dans N jours (N < 0 : il y a N jours)
export GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 DOTFILES_NO_FETCH=1   # pas de réseau (dotfiles update a son parcours)
fail=0; pass=0; journeys=0; current=""
SECRETS="ghp_PERSO|glpat-AAA|ABSKbedrock|sk-test-key|ghp_ASSO|ghp_PKG|svc_PERSO|svc_OTHER|vieux_tok|ROTNOUVEAU|phrase_asso|fluxsecret_|ncsecret_|bearsecret_|outsecret_"

# zsh_or_skip "ce qui ne sera pas vérifié" : vrai si zsh est là ; sinon le saut est dit (et compte comme un échec avec CI=1)
zsh_or_skip() { command -v zsh >/dev/null 2>&1 && return 0; echo "  SAUTÉ sans zsh : $1"; echo "@@SKIP $PART : $1 (pas de zsh)"; return 1; }

# check "comportement" 'condition' ['condition'…] — toutes doivent réussir, dans l'ordre
check() {
  local name="$1" c; shift
  for c in "$@"; do
    if ! eval "$c"; then
      fail=$((fail + 1)); echo "  FAIL $name"; echo "       ↳ $c"
      # TRACE_FAIL=1 : la condition fautive rejouée avec la trace de chaque commande
      [ -z "${TRACE_FAIL:-}" ] || { echo "  --- trace ---"; ( set -x; eval "$c" ) 2>&1 | tail -30 | cut -c1-300; echo "  --- fin ---"; }
      return
    fi
  done
  pass=$((pass + 1)); echo "  ok   $name"
  # TIMING=2 : durée depuis la vérification précédente (préparation comprise), pour trouver ce qui coûte dans un parcours
  [ "${TIMING:-}" != 2 ] || { printf '       ⏱ %ss\n' "$((SECONDS - ${cstart:-$SECONDS}))"; }; cstart=$SECONDS
}
invariants() {
  [ -n "$current" ] || return 0
  python3 -c "import tomllib,sys;tomllib.load(open(sys.argv[1],'rb'))" "$cfg" 2>/dev/null \
    || { fail=$((fail + 1)); echo "  FAIL [invariant] config TOML invalide après « $current »"; }
  if grep -rqE "$SECRETS" "$HOME" --exclude-dir=.mock-kc 2>/dev/null; then
    fail=$((fail + 1)); echo "  FAIL [invariant] jeton en clair sur disque après « $current »"
  fi
}
# TIMING=1 : durée de chaque parcours et nombre d'appels aux faux outils (où part le temps)
journey_end() { [ -z "${TIMING:-}" ] || [ -z "$current" ] || printf '       ⏱ %ss\n' "$((SECONDS - jstart))"; }
jstart=$SECONDS
journey() { invariants; journey_end; jstart=$SECONDS; cstart=$SECONDS; current="$1"; journeys=$((journeys + 1)); echo "── $1"; }
export MOCK_CALLS="$T/calls.log"; [ -n "${TIMING:-}" ] || unset MOCK_CALLS

cfg="$HOME/.config/chezmoi/chezmoi.toml"; bf="$HOME/.config/dotfiles/Brewfile"
tz="$HOME/.config/zsh/generated/tools.zsh"; oc="$HOME/.config/opencode/opencode.json"
mc="$HOME/.config/mise/conf.d/dotfiles.toml"
py() { python3 -c "import tomllib,sys;d=tomllib.load(open(sys.argv[1],'rb'));$1" "$cfg"; }
apps_in_cfg() { py "print(' '.join(a['source']+':'+a['name'] for a in d['data'].get('apps',[])))"; }
# cl DOSSIER [ENV=…] : lance la fonction claude() générée dans ce dossier, avec un faux claude ; clog : ce qu'il a reçu
cl() { : > "$HOME/.mock-claude.log"; ( cd "$1" && shift && env "$@" MOCK_CLAUDE_LOG="$HOME/.mock-claude.log" PATH="$REPO/tests/mock-claude:$PATH" bash -c '. "$1"; claude' _ "$tz" >/dev/null 2>"$HOME/.mock-claude.err" ); }
clog() { tail -1 "$HOME/.mock-claude.log"; }
mac_status_fixture() { # mac_status_fixture DOSSIER — un état du Mac comme l'écrit dotfiles status (#225)
  mkdir -p "$1"; jq -n --argjson e "$(( $(date +%s) - 600 ))" '{level: "alert", generated: "x", epoch: $e,
    packages: {missing: [{source: "brew", name: "outil-absent-un"}, {source: "brew", name: "outil-absent-deux"}], undeclared: [{source: "brew", name: "hors-cat"}]},
    tokens: [{name: "gitlab-pro", state: "expired", days: -1}, {name: "github-perso", state: "soon", days: 3}, {name: "calme", state: "ok", days: 90}],
    residues: [{kind: "Caches", path: "/Users/jean/Library/Caches/com.secret.app", id: "com.secret.app", kb: 9}],
    prefs: {drift: []}, updates: {brew: ["jq"], dotfiles: {behind: 2}}, export: {last: "2026-11-10", days: 40, remind: true}}' > "$1/status.json"
}
cred() { (cd "$1" && printf 'protocol=https\nhost=%s\n\n' "$2" | git credential fill 2>/dev/null | sed -n 's/^password=//p'); }
has() { printf '%s' "$1" | grep -q -- "$2"; }
st() { S="$(dotfiles status --json "$@")"; }; js() { printf '%s' "$S" | jq -r "$1"; }   # status --json, puis une valeur
cj="$HOME/.claude.json"; ocj="$HOME/.config/opencode/opencode.json"


# Un Mac de test vierge : config chezmoi minimale, trousseau initialisé
new_mac() {
  mkdir -p "$HOME/.config/chezmoi"
  printf 'sourceDir = "%s"\n\n[data]\nworkspace_root = "~/workspace"\n' "$REPO" > "$cfg"
  chezmoi apply >/dev/null
  secret init >/dev/null
}

# Les parties, un fichier chacune (#194) : chargées ici, lancées par PART ci-dessous
for _p in "$REPO"/tests/parties/*.sh; do . "$_p"; done; unset _p

case "$PART" in config) part_config ;; packages) part_packages ;; update) part_update ;; brain) part_brain ;; casquettes) part_casquettes ;; cockpit) part_cockpit ;; interface) part_interface ;; *) echo "PART inconnue : $PART ($PARTS)"; exit 2 ;; esac

invariants; journey_end
echo "@@RESULT $pass $journeys $fail"
echo; echo "[$PART] $pass comportements vérifiés en $journeys parcours, $fail échec(s)"
if [ -n "${TIMING:-}" ]; then
  echo "Durée totale : ${SECONDS}s. Appels aux faux outils :"
  [ -f "$MOCK_CALLS" ] && sort "$MOCK_CALLS" | uniq -c | sort -rn | head -12 | sed 's/^/  /'
fi
[ "${KEEP:-0}" = 1 ] && echo "HOME de test : $HOME" || rm -rf "$T"
[ $fail = 0 ]
