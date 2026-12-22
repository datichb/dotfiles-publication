# shellcheck shell=bash
# Bibliothèque commune des outils dotfiles (secret, dotfiles, dotfiles-git-credential…).
# Compatible bash 3.2 (celui de macOS) : pas de tableaux associatifs, pas de ${x,,}.
# Ses variables sont lues par les commandes qui chargent ce fichier, ce que shellcheck ne voit pas :
# shellcheck disable=SC2034

DOTFILES_KEYCHAIN="${DOTFILES_KEYCHAIN:-work-secrets.keychain-db}"
# casquette_keychains [--avec-principal] : les trousseaux de casquettes de ce Mac (secrets-<casquette>.keychain-db),
# un nom par ligne ; avec --avec-principal, work-secrets.keychain-db à la fin s'il existe
casquette_keychains() {
  local f n s
  for f in "$HOME/Library/Keychains"/secrets-*.keychain-db; do
    [ -e "$f" ] || continue
    n="${f##*/}"; s="${n#secrets-}"; s="${s%.keychain-db}"
    case "$s" in ""|*[!a-z0-9-]*) continue ;; esac
    printf '%s\n' "$n"
  done
  [ "${1:-}" = --avec-principal ] && [ -e "$HOME/Library/Keychains/work-secrets.keychain-db" ] && printf '%s\n' work-secrets.keychain-db
  return 0
}
DOTFILES_SERVICE_PREFIX="dotfiles"
DOTFILES_CONFIG_DIR="$HOME/.config/dotfiles"
DOTFILES_STATE_DIR="$HOME/.local/state/dotfiles"
DOTFILES_EXPIRY_FILE="$DOTFILES_STATE_DIR/expiry.tsv"
DOTFILES_ACCOUNTS_TSV="$DOTFILES_CONFIG_DIR/accounts.tsv"
CHEZMOI_CONFIG="${CHEZMOI_CONFIG:-$HOME/.config/chezmoi/chezmoi.toml}"
SECURITY_BIN="${SECURITY_BIN:-security}"

# ── Affichage ────────────────────────────────────────────────────────────────
# Couleurs seulement vers un terminal ; NO_COLOR les coupe, DOTFILES_COLOR=always les force.
# color_on FD → code 0 si ce descripteur doit être colorié
color_on() {
  [ -z "${NO_COLOR:-}" ] || return 1
  [ "${DOTFILES_COLOR:-}" = always ] && return 0
  [ "${DOTFILES_COLOR:-}" = never ] && return 1
  [ -t "$1" ] && [ "${TERM:-}" != dumb ]
}
# set_colors FD : C_B (gras) C_D (atténué) C_G (vert) C_Y (jaune) C_R (rouge) C_C (cyan) C_Z (fin)
set_colors() {
  if color_on "${1:-1}"; then
    C_B=$'\033[1m' C_D=$'\033[2m' C_G=$'\033[32m' C_Y=$'\033[33m' C_R=$'\033[31m' C_C=$'\033[36m' C_Z=$'\033[0m'
  else
    C_B="" C_D="" C_G="" C_Y="" C_R="" C_C="" C_Z=""
  fi
}
set_colors 1
_e() { color_on 2 && printf '%s' "$1"; }   # code couleur pour stderr

# Un conseil « … → commande » : la commande est en gras (c'est elle qu'on copie), la flèche atténuée
_hint() { # _hint TEXTE DIM FIN [GRAS]
  case "$1" in *" → "*) printf '%s %s→%s %s%s%s' "${1%% → *}" "$2" "$3" "${4:-}" "${1#* → }" "$3" ;; *) printf '%s' "$1" ;; esac
}
die()  { printf '%s✗%s %s\n' "$(_e $'\033[31m')" "$(_e $'\033[0m')" "$*" >&2; exit 1; }
info() { printf '%s\n' "$*"; }
ok()   { printf '%s%s✓%s %s\n' "${DOTFILES_IND:-  }" "$C_G" "$C_Z" "$(_hint "$*" "$C_D" "$C_Z" "$C_B")"; }
warn() { [ -z "${DOTFILES_WARN_FILE:-}" ] || printf '%s\n' "$*" >> "$DOTFILES_WARN_FILE"; printf '%s%s⚠%s %s\n' "${DOTFILES_IND:-  }" "$(_e $'\033[33m')" "$(_e $'\033[0m')" "$(_hint "$*" "$(_e $'\033[2m')" "$(_e $'\033[0m')" "$(_e $'\033[1m')")" >&2; }
# Titre de section (comme dans status et clean) : ligne vide, titre en gras et cyan, complément atténué
section() { printf '\n  %s%s%s%s' "$C_B" "$C_C" "$1" "$C_Z"; [ -z "${2:-}" ] || printf '  %s%s%s' "$C_D" "$2" "$C_Z"; printf '\n'; }
# Étape d'une commande qui lance d'autres outils
step() { printf '  %s→%s %s\n' "$C_D" "$C_Z" "$*"; }
# Tableaux (list) : en-tête atténué, lignes décalées comme les sections ; vide = une ligne avec son conseil
thead() { local f="$1"; shift; printf '  %s' "$C_D"; printf "$f" "$@"; printf '%s\n' "$C_Z"; }
trow()  { local f="$1"; shift; printf '  '; printf "$f" "$@"; printf '\n'; }
empty() { printf '  %s\n' "$(_hint "$*" "$C_D" "$C_Z" "$C_B")"; }
# table : des lignes TSV sur l'entrée, la première est l'en-tête (atténué). Chaque colonne prend la
# largeur de son contenu le plus long, plus deux espaces. Les largeurs comptent les caractères, pas
# les octets (accents) ni les codes de couleur.
table() {
  LC_ALL=C awk -F'\t' -v D="$C_D" -v Z="$C_Z" '
    function w(s,   t) { t = s; gsub(/\033\[[0-9;]*m/, "", t); gsub(/[\200-\277]/, "", t); return length(t) }
    { n = NR; nf[NR] = NF; for (i = 1; i <= NF; i++) { c[NR, i] = $i; if (i < NF && w($i) > W[i]) W[i] = w($i) } }
    END {
      for (r = 1; r <= n; r++) {
        line = "  " (r == 1 ? D : "")
        for (i = 1; i <= nf[r]; i++) {
          line = line c[r, i]
          if (i < nf[r]) line = line sprintf("%" (W[i] - w(c[r, i]) + 2) "s", "")
        }
        sub(/ +$/, "", line)
        print line (r == 1 ? Z : "")
      }
    }'
}

# ── Saisie ───────────────────────────────────────────────────────────────────
# ask VAR "Question" [défaut]
ask() {
  local _var="$1" _q="$2" _def="${3:-}" _ans
  if [ -n "$_def" ]; then printf '  %s [%s] : ' "$_q" "$_def"; else printf '  %s : ' "$_q"; fi
  IFS= read -r _ans || _ans=""
  # Espaces, tabulations et retour chariot en début et en fin : souvent collés avec la réponse
  _ans="${_ans#"${_ans%%[![:space:]]*}"}"; _ans="${_ans%"${_ans##*[![:space:]]}"}"
  [ -z "$_ans" ] && _ans="$_def"
  printf -v "$_var" '%s' "$_ans"
}

# ask_yn "Question" o|n  → code retour 0 pour oui. Même retrait que ask. Une réponse inconnue
# est redemandée (deux fois) au lieu de valoir « non » ; sans réponse (fin de l'entrée) : le défaut.
ask_yn() {
  local _q="$1" _def="${2:-n}" _ans _hint="[o/N]" _try=0
  [ "$_def" = o ] && _hint="[O/n]"
  _q="${_q#"${_q%%[![:space:]]*}"}"
  while :; do
    printf '  %s %s ' "$_q" "$_hint"
    IFS= read -r _ans || { [ "$_def" = o ]; return; }
    _ans="${_ans#"${_ans%%[![:space:]]*}"}"; _ans="${_ans%"${_ans##*[![:space:]]}"}"
    [ -z "$_ans" ] && _ans="$_def"
    case "$_ans" in o|O|oui|Oui|OUI|y|Y|yes) return 0 ;; n|N|non|Non|NON|no) return 1 ;; esac
    _try=$((_try + 1)); [ "$_try" -lt 3 ] || return 1
    printf '  %sRéponds o (oui) ou n (non).%s\n' "$C_D" "$C_Z"
  done
}

# interactive : une personne est là pour répondre (terminal), ou les tests le simulent
interactive() { [ -t 0 ] || [ -n "${DOTFILES_INTERACTIVE:-}" ]; }

# choose VAR "Question" [--default D] CHOIX… — un choix dans une liste : numéro ou nom.
# Avec fzf et un vrai terminal, la liste est filtrable ; sinon un menu numéroté. Vide : le défaut.
choose() {
  local _var="$1" _q="$2" _def="" _ans _i _n _try=0
  shift 2
  [ "${1:-}" = --default ] && { _def="$2"; shift 2; }
  [ $# -gt 0 ] || return 1
  if [ -t 0 ] && [ -t 2 ] && [ -z "${DOTFILES_NO_FZF:-}" ] && command -v fzf >/dev/null 2>&1 && [ $# -gt 1 ]; then
    _ans="$(printf '%s\n' "$@" | fzf --height=40% --reverse --prompt="$_q › " ${_def:+--query="$_def"} 2>/dev/tty)" || return 1
    printf -v "$_var" '%s' "$_ans"; return 0
  fi
  _n=0; for _i in "$@"; do _n=$((_n + 1)); printf '    %s%2d.%s %s\n' "$C_D" "$_n" "$C_Z" "$_i"; done
  while :; do
    if [ -n "$_def" ]; then printf '  %s [%s] : ' "$_q" "$_def"; else printf '  %s [1-%s] : ' "$_q" "$_n"; fi
    IFS= read -r _ans || _ans=""
    _ans="${_ans#"${_ans%%[![:space:]]*}"}"; _ans="${_ans%"${_ans##*[![:space:]]}"}"
    [ -n "$_ans" ] || _ans="$_def"
    case "$_ans" in
      ''|*[!0-9]*) for _i in "$@"; do [ "$_i" = "$_ans" ] && { printf -v "$_var" '%s' "$_ans"; return 0; }; done ;;
      *) if [ "$_ans" -ge 1 ] && [ "$_ans" -le "$_n" ]; then _n=0; for _i in "$@"; do _n=$((_n + 1)); [ "$_n" = "$_ans" ] && { printf -v "$_var" '%s' "$_i"; return 0; }; done; fi ;;
    esac
    _try=$((_try + 1)); [ "$_try" -lt 3 ] || return 1
    [ -n "$_ans" ] && printf '  %s« %s » n’est pas dans la liste : un numéro ou un nom.%s\n' "$C_D" "$_ans" "$C_Z"
    [ -z "$_ans" ] && [ -z "$_def" ] && return 1
  done
}

# ── Validation ───────────────────────────────────────────────────────────────
valid_name()  { printf '%s' "$1" | grep -Eq '^[a-z0-9][a-z0-9-]{0,40}$'; }
valid_host()  { printf '%s' "$1" | grep -Eq '^[A-Za-z0-9.-]+(:[0-9]+)?$'; }
valid_email() { printf '%s' "$1" | grep -Eq '^[^"\\[:space:]]+@[^"\\[:space:]]+$'; }
# Raison du refus d'un email (pour un message utile : un espace collé est invisible)
email_problem() {
  case "$1" in
    "") echo "vide" ;;
    *[[:space:]]*) echo "il contient un espace ou une tabulation (souvent collé avec le texte)" ;;
    *'"'*|*'\'*) echo "il contient un guillemet ou un antislash" ;;
    *@*@*) echo "il contient plusieurs @" ;;
    *@) echo "rien après le @" ;;
    @*) echo "rien avant le @" ;;
    *@*) echo "format inattendu" ;;
    *) echo "il manque le @" ;;
  esac
}
valid_region(){ printf '%s' "$1" | grep -Eq '^[a-z]{2}(-[a-z]+)+-[0-9]$'; }
# Texte libre sans guillemet, antislash ni retour à la ligne (sûr pour TOML et gitconfig)
valid_text()  {
  case "$1" in *'"'*|*'\'*) return 1 ;; esac
  [ "$(printf '%s' "$1" | wc -l | tr -d ' ')" = 0 ]
}
# Adresse d'un service qui reçoit une clé : https obligatoire (en http, la clé
# circulerait en clair), sauf sur cette machine (localhost, 127.0.0.1, [::1]).
valid_url()    {
  printf '%s' "$1" | grep -Eq '^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$' \
    || printf '%s' "$1" | grep -Eq '^http://(localhost|127\.0\.0\.1|\[::1\])(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$'
}
# Raison du refus d'une adresse (message utile)
url_problem() {
  case "$1" in
    http://*) echo "http:// n'est accepté que pour localhost, 127.0.0.1 ou [::1] : ailleurs, la clé circulerait en clair. Utilise https://" ;;
    https://*) echo "caractères inattendus (attendu : https://hôte[:port][/chemin])" ;;
    *) echo "elle doit commencer par https://" ;;
  esac
}
# Adresse d'une passerelle sans « / » final ni « /v1 » (chaque outil ajoute ce qu'il lui faut)
normalize_url() { local u="${1%/}"; u="${u%/v1}"; printf '%s' "${u%/}"; }
# Liste de modèles séparés par des virgules (espaces ignorés)
normalize_models() { printf '%s' "$1" | tr -d ' '; }
valid_models() { printf '%s' "$1" | grep -Eq '^[A-Za-z0-9._:/@-]+(,[A-Za-z0-9._:/@-]+)*$'; }
valid_model()  { [ -z "$1" ] || printf '%s' "$1" | grep -Eq '^[A-Za-z0-9._:/@-]+$'; }

valid_date() {
  printf '%s' "$1" | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' || return 1
  date -j -f %Y-%m-%d "$1" +%s >/dev/null 2>&1 || date -d "$1" +%s >/dev/null 2>&1
}

today()         { date +%Y-%m-%d; }
# Jours entre aujourd'hui et une date AAAA-MM-JJ (négatif si passée)
days_until() {
  local d t
  d="$(date -j -f %Y-%m-%d "$1" +%s 2>/dev/null || date -d "$1" +%s 2>/dev/null)" || return 1
  t="$(date -j -f %Y-%m-%d "$(today)" +%s 2>/dev/null || date -d "$(today)" +%s)"
  # Arrondi au jour le plus proche dans les deux sens (la division entière tronque vers zéro :
  # sans cela, une date passée de 2 jours donnait « depuis 1 jour »)
  if [ "$d" -ge "$t" ]; then printf '%s' $(( (d - t + 43200) / 86400 )); else printf '%s' $(( -((t - d + 43200) / 86400) )); fi
}
# pl N SINGULIER PLURIEL — « 1 fichier », « 3 fichiers » (0 et 1 au singulier, comme en français)
pl() { if [ "${1:-0}" -gt 1 ] 2>/dev/null; then printf '%s %s' "$1" "$3"; else printf '%s %s' "${1:-0}" "$2"; fi; }
# when_date AAAA-MM-JJ — « dans 6 jours (25/12) », « depuis 2 jours (16/12) », « aujourd’hui (19/12) »
when_date() {
  local d n ddmm
  ddmm="$(printf '%s' "$1" | awk -F- '{ print $3 "/" $2 }')"
  n="$(days_until "$1")" || { printf '%s' "$1"; return 0; }
  if [ "$n" -gt 0 ]; then d="dans $(pl "$n" jour jours)"
  elif [ "$n" -lt 0 ]; then d="depuis $(pl $(( -n )) jour jours)"
  else d="aujourd’hui"; fi
  printf '%s (%s)' "$d" "$ddmm"
}
date_plus_days(){ date -v+"$1"d +%Y-%m-%d 2>/dev/null || date -d "+$1 days" +%Y-%m-%d; }
expand_tilde() {
  # shellcheck disable=SC2088  # les motifs sont bien le tilde écrit tel quel
  case "$1" in
    "~")   printf '%s' "$HOME" ;;
    "~/"*) printf '%s/%s' "$HOME" "${1#\~/}" ;;
    *)     printf '%s' "$1" ;;
  esac
}

# ── Casquettes (module brain, ADR 0004) ──────────────────────────────────────
# Lues dans <dépôt de contexte>/casquettes.toml, seulement si le module brain est
# actif. Sans lui, ou sans ce fichier, aucune casquette : un seul trousseau.
# Chargées une fois par processus (variables _CASQ_*).
_CASQ_LOADED=0 _CASQ_FILE="" _CASQ_MAP=""
casquettes_load() {
  [ "$_CASQ_LOADED" = 1 ] && return 0
  _CASQ_LOADED=1
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  local r
  r="$(awk '
    /^[ \t]*\[/ { t = $0; gsub(/[ \t]/, "", t); d = (t == "[data]"); next }
    d && /^[ \t]*brain[ \t]*=/      { v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]*(#.*)?$/, "", v); b = v }
    d && /^[ \t]*brain_repo[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*"/, "", v); sub(/".*$/, "", v); r = v }
    END { if (b == "true" && r != "") print r }' "$CHEZMOI_CONFIG")"
  [ -n "$r" ] || return 0
  r="$(expand_tilde "$r")/casquettes.toml"
  [ -f "$r" ] || return 0
  _CASQ_FILE="$r"
  _CASQ_MAP="$(casquettes_parse "$r")"
}
# casquettes_parse FICHIER → TSV : « casquette<TAB> » par casquette, puis
# « casquette<TAB>compte » par compte cité (tableaux sur une ou plusieurs lignes)
casquettes_parse() {
  awk '
    function grab(l,   x) {
      sub(/#.*$/, "", l)
      while (match(l, /"[^"]*"/)) { x = substr(l, RSTART + 1, RLENGTH - 2); if (x != "") print s "\t" x; l = substr(l, RSTART + RLENGTH) }
      return index(l, "]") > 0
    }
    /^[ \t]*\[[A-Za-z0-9_-]+\][ \t]*(#.*)?$/ { s = $0; sub(/^[ \t]*\[/, "", s); sub(/\].*$/, "", s); print s "\t"; arr = 0; next }
    /^[ \t]*\[/ { s = ""; arr = 0; next }
    s == "" { next }
    arr { if (grab($0)) arr = 0; next }
    /^[ \t]*comptes[ \t]*=/ { l = $0; sub(/^[^=]*=/, "", l); if (!grab(l)) arr = 1 }
  ' "$1"
}
casquettes_active() { casquettes_load; [ -n "$_CASQ_FILE" ]; }

# ── Casquette dans l'invite (#215) ───────────────────────────────────────────
# invite_casquettes_write : ~/.config/zsh/generated/casquettes.zsh, la table « dossier du compte git →
# COULEUR symbole nom », lue une fois par shell ; functions.zsh choisit à chaque cd et pose la variable que
# starship affiche, sans aucun processus au prompt. Refaite par dotfiles-generate et par chaque commande qui
# change les casquettes (une seconde de moins qu'une régénération complète). Sans casquettes : retirée.
invite_casquettes_write() {
  local zsh_gen="$HOME/.config/zsh/generated" casq_tmp idents d acc var sym name
  mkdir -p "$zsh_gen"
  _CASQ_LOADED=0
  if ! casquettes_active || ! command -v python3 >/dev/null 2>&1; then rm -f "$zsh_gen/casquettes.zsh"; return 0; fi
  idents="$(python3 -c '
import importlib.util, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location("contexte", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
var = lambda c: "DOTFILES_CASQ_" + c.upper().replace("-", "_")
for c in m.casquettes_info(Path(sys.argv[2])):
    print("\t".join(("=", var(c["couleur"]), c["symbole"], c["name"])))   # apparence de chaque casquette
    for a in c["comptes"]:
        print("\t".join((a, var(c["couleur"]), c["symbole"], c["name"])))
print("\t".join(("-", var(m.CASQ_COMMUN[1]), m.CASQ_COMMUN[0], "commun")))   # « - » : un champ vide disparaîtrait à la lecture
' "${DOTFILES_LIB:-$HOME/.local/lib/dotfiles}/contexte.py" "$(dirname "$_CASQ_FILE")" 2>/dev/null)" || return 0
  casq_tmp="$(mktemp "$zsh_gen/.casquettes.XXXXXX")" || return 0
  # Apparence par casquette (status et barre des menus) : casquette<TAB>symbole
  mkdir -p "$DOTFILES_STATE_DIR" && printf '%s\n' "$idents" | awk -F'\t' '$1 == "=" || $1 == "-" { print $4 "\t" $3 }' > "$DOTFILES_STATE_DIR/casquettes-apparence.tsv"
  {
    printf '# Généré par dotfiles (casquette dans l’invite) : ne pas modifier\ntypeset -gA _dotfiles_casq_dirs\n'
    printf '%s\n' "$idents" | while IFS="$(printf '\t')" read -r acc var sym name; do
      [ -n "$var" ] && [ "$acc" != "=" ] || continue
      if [ "$acc" = - ]; then printf '_dotfiles_casq_commun=%q\n' "$var $sym $name"; continue; fi
      d="$(awk -F'\t' -v a="$acc" '$1 == a && ($2 == "github" || $2 == "gitlab") { print $5 }' "$DOTFILES_ACCOUNTS_TSV" 2>/dev/null)"
      [ -n "$d" ] && printf '_dotfiles_casq_dirs[%q]=%q\n' "$d" "$var $sym $name"
    done
    printf 'autoload -Uz add-zsh-hook && add-zsh-hook chpwd _dotfiles_casq_chpwd && _dotfiles_casq_chpwd\n'
  } > "$casq_tmp" && mv "$casq_tmp" "$zsh_gen/casquettes.zsh"
}


# ── Complétion (zsh : _dotfiles, _secret) ─────────────────────────────────────
# complete_usage MOT… : candidats pour le dernier mot, tirés de l'aide (lue sur stdin), pour que
# la complétion ne puisse pas diverger de l'aide. Une entrée = la syntaxe en tête d'une ligne
# « ␣␣commande … » (jusqu'à deux espaces) ; plusieurs entrées par ligne séparées par « · ».
# Imprime les mots fixes (sous-commandes, options, choix a|b) et, tels quels, les paramètres
# (<nom>, <compte>, [écran]…), que l'appelant remplace par des valeurs (complete_values).
complete_usage() {
  local cur; eval "cur=\${$#}"
  awk -v n="$#" -v cur="$cur" -v words="$*" '
    BEGIN { split(words, w, " ") }
    function param(t) { return t ~ /^</ || t ~ /^\[</ || t ~ /^\[[a-zé]/ || t ~ /^[A-Z]+$/ || t ~ /…/ }
    function emit(t,   k, m, a) {
      if (t ~ /^\[[^-<]/) { print t; return }                       # [écran], [fichier] : paramètre facultatif
      if (t ~ /^\[?<[^>|]*\|/) { sub(/^\[?</, "", t); sub(/\|.*$/, "", t); print "<" t ">"; return }   # <compte|""> : le paramètre
      gsub(/^\[|\]$|…$/, "", t)
      if (t ~ /^<[^>]*>$/ && index(t, "|") == 0) { print t; return }
      gsub(/^<|>$/, "", t)
      m = split(t, a, "|"); for (k = 1; k <= m; k++) if (a[k] ~ /^-?-?[a-z][a-z0-9_-]*$/) print a[k]
    }
    /^  [a-z]/ {
      s = substr($0, 3); i = index(s, "  "); if (i) s = substr(s, 1, i - 1)
      gsub(/ \| /, "|", s)                                            # « on | off » : un seul choix
      m = split(s, e, " · ")
      for (j = 1; j <= m; j++) {
        c = split(e[j], t, " "); ok = 1
        for (k = 1; k < n && ok; k++) if (k > c || (!param(t[k]) && t[k] != w[k] && !(t[k] ~ /\|/))) ok = 0
        if (!ok) continue
        if (cur ~ /^-/) { for (k = 2; k <= c; k++) if (t[k] ~ /^\[?--?[a-z]/) emit(t[k]) }
        else if (n <= c) emit(t[n])
      }
    }' | awk '!seen[$0]++'
}
casquette_names()   { casquettes_load; printf '%s\n' "$_CASQ_MAP" | awk -F'\t' '$1 != "" && !seen[$1]++ { print $1 }'; }
casquette_known()   { [ "$1" = commun ] || casquette_names | grep -qxF -- "$1"; }
# casquette_owner COMPTE → la casquette qui cite ce compte (vide : aucune, donc commun)
casquette_owner() {
  casquettes_load
  printf '%s\n' "$_CASQ_MAP" | awk -F'\t' -v n="$1" '$2 == n { print $1; exit }'
}
# casquette_here → casquette du dossier courant : celle du compte git dont le dossier
# le contient (le plus précis l'emporte), sinon « commun ». Rien si pas de casquettes.
casquette_here() {
  casquettes_active || return 1
  local acc="" cwd c=""
  if [ -f "$DOTFILES_ACCOUNTS_TSV" ]; then
    cwd="$(pwd -P 2>/dev/null || pwd)"
    acc="$(awk -F'\t' -v cwd="$cwd" '
      ($2 == "github" || $2 == "gitlab") && $5 != "" && (cwd == $5 || index(cwd, $5 "/") == 1) && length($5) > bl { b = $1; bl = length($5) }
      END { print b }' "$DOTFILES_ACCOUNTS_TSV")"
  fi
  [ -n "$acc" ] && c="$(casquette_owner "$acc")"
  printf '%s\n' "${c:-commun}"
}
# gateway_allowed COMPTE — le compte IA peut-il servir dans le dossier courant ?
# Oui s'il est commun, ou s'il appartient à la casquette du dossier. Sans casquettes
# (module brain absent), aucun filtre. Hors dossier de casquette : seulement commun.
gateway_allowed() {
  casquettes_active || return 0
  local owner here
  owner="$(casquette_owner "$1")"
  [ -z "$owner" ] || [ "$owner" = commun ] && return 0
  here="$(casquette_here)"
  [ "$owner" = "$here" ]
}
# casquette_passerelle CASQUETTE → compte IA choisi dans casquettes.toml (vide si aucun)
casquette_passerelle() {
  casquettes_load
  [ -n "$_CASQ_FILE" ] || return 0
  awk -v want="$1" '
    /^[ \t]*\[[A-Za-z0-9_-]+\][ \t]*(#.*)?$/ { s = $0; sub(/^[ \t]*\[/, "", s); sub(/\].*$/, "", s); next }
    /^[ \t]*\[/ { s = ""; next }
    s == want && /^[ \t]*passerelle[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*"/, "", v); sub(/".*$/, "", v); print v; exit }
  ' "$_CASQ_FILE"
}
# gateway_type COMPTE → litellm | bedrock (vide sinon). Lit accounts.tsv (déjà généré) :
# un seul awk, sans relire la config chezmoi, car appelé à chaque lancement d'un outil.
gateway_type() {
  [ -f "$DOTFILES_ACCOUNTS_TSV" ] || return 0
  awk -F'\t' -v n="$1" '$1 == n && ($2 == "litellm" || $2 == "bedrock") { print $2; exit }' "$DOTFILES_ACCOUNTS_TSV"
}
# gateway_global_account COMPTE_DE_L_OUTIL → compte écrit dans les réglages globaux de
# l'outil (lus aussi par l'éditeur et l'appli de bureau) : le défaut commun, ou, sans
# casquettes, le compte de l'outil. Un compte de casquette n'y figure jamais. Vide sinon.
gateway_global_account() {
  local d o; d="$(data_get gateway_default)"
  if [ -n "$d" ] && [ -n "$(gateway_type "$d")" ]; then
    o="$(casquette_owner "$d")"
    if ! casquettes_active || [ -z "$o" ] || [ "$o" = commun ]; then printf '%s\n' "$d"; return 0; fi
  fi
  casquettes_active || printf '%s\n' "$1"
}
# opencode_config_json ID URL MODELS MODEL SMALL LIMIT CACHE → configuration opencode d'un
# compte LiteLLM : fournisseur ID (compatible OpenAI), modèle par défaut, sous-agent explore.
# limit → compaction plus tôt (limit.input) ; cache → points de cache Anthropic sur les
# modèles Claude, que opencode ne pose pas lui-même derrière un proxy compatible OpenAI.
# Une adresse de cette machine : serveur de modèles local (LM Studio, Ollama), ADR 0018
is_local_url() { printf '%s' "$1" | grep -Eq '^https?://(localhost|127\.0\.0\.1|\[::1\])(:[0-9]+)?(/|$)'; }

# opencode_config_json ID URL MODÈLES MODÈLE PETIT LIMITE CACHE [CONTEXTE]
# CONTEXTE (champ context du compte, en tokens) : la limite déclarée telle quelle, sans plancher (ADR 0018)
opencode_config_json() {
  local id="$1" url="$2" models="$3" model="$4" small="$5" lim="$6" cache="$7" ctx="${8:-}" label=LiteLLM
  [ -n "$model" ] || model="${models%%,*}"
  case ",$models," in *",$small,"*) ;; *) small="" ;; esac
  case "$ctx" in *[!0-9]*) ctx="" ;; esac
  if is_local_url "$url"; then label=Local; small=""; cache=""; fi
  jq -nc --arg id "$id" --arg url "$url/v1" --arg models "$models" --arg model "$model" \
      --arg small "$small" --arg lim "$lim" --arg cache "$cache" --arg ctx "$ctx" --arg label "$label" '
    (if $ctx != "" then ($ctx | tonumber) as $c | {limit: {context: $c, output: ([32000, ($c / 4 | floor)] | min)}}
     elif $lim == "" then {} else
      {limit: {context: ([200000, ($lim | tonumber)] | max), input: ($lim | tonumber), output: 32000}} end) as $l
    | ($models | split(",") | map({key: ., value: ({name: .} + $l
        + (if $cache == "on" and test("claude"; "i") then {compatibility: {cacheFormat: "anthropic"}} else {} end))})
      | from_entries) as $m
    | {model: ($id + "/" + $model),
       providers: {($id): {name: $label, env: ["LITELLM_API_KEY"],
         package: "@opencode/ai/providers/openai-compatible",
         settings: {baseURL: $url}, models: $m}}}
    + (if $small == "" then {} else {agents: {explore: {model: ($id + "/" + $small)}}} end)'
}
# gateway_resolve OUTIL → compte IA à utiliser dans le dossier courant (sur stdout).
# Ordre : DOTFILES_GATEWAY ; passerelle de la casquette, ou son seul compte LiteLLM ;
# défaut commun (gateway_default) ; compte configuré pour l'outil. Toujours filtré par
# gateway_allowed. Sans compte utilisable : message sur stderr, code 1.
gateway_resolve() {
  local tool="${1//-/_}" c a here n
  if [ -n "${DOTFILES_GATEWAY:-}" ]; then
    a="$DOTFILES_GATEWAY"
    case "$(gateway_type "$a")" in litellm|bedrock) ;; *) echo "DOTFILES_GATEWAY : « $a » n'est pas un compte LiteLLM ou Bedrock" >&2; return 1 ;; esac
    gateway_allowed "$a" || { echo "Le compte « $a » n'est pas autorisé ici (casquette « $(casquette_owner "$a") », dossier « $(casquette_here) »)" >&2; return 1; }
    printf '%s\n' "$a"; return 0
  fi
  if casquettes_active; then
    here="$(casquette_here)"
    a="$(casquette_passerelle "$here")"
    if [ -n "$a" ] && [ -n "$(gateway_type "$a")" ] && gateway_allowed "$a"; then printf '%s\n' "$a"; return 0; fi
    n="$(awk -F"\t" '$2 == "litellm" { print $1 }' "$DOTFILES_ACCOUNTS_TSV" 2>/dev/null | while IFS= read -r c; do
          [ "$(casquette_owner "$c")" = "$here" ] && [ "$here" != commun ] && printf '%s\n' "$c"; done)"
    if [ -n "$n" ] && [ "$(printf '%s\n' "$n" | wc -l | tr -d ' ')" = 1 ]; then printf '%s\n' "$n"; return 0; fi
  fi
  a="$(data_get gateway_default)"
  if [ -n "$a" ] && [ -n "$(gateway_type "$a")" ] && gateway_allowed "$a"; then printf '%s\n' "$a"; return 0; fi
  a="$(toml_tools | awk -F'\t' -v k="$tool" '$1 == k { print $3 }')"
  if [ -n "$a" ] && gateway_allowed "$a"; then printf '%s\n' "$a"; return 0; fi
  echo "Aucun compte IA autorisé ici (dossier « $(casquette_here 2>/dev/null || echo -) »). → DOTFILES_GATEWAY=<compte> ou dotfiles set casquette <nom> passerelle <compte>" >&2
  return 1
}


# ── Connecteurs partagés (module brain, ADR 0004 § 3) ────────────────────────
# Dossier du dépôt de contexte si le module est actif (sinon rien)
brain_dir() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  local r
  r="$(awk '
    /^[ \t]*\[/ { t = $0; gsub(/[ \t]/, "", t); d = (t == "[data]"); next }
    d && /^[ \t]*brain[ \t]*=/      { v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]*(#.*)?$/, "", v); b = v }
    d && /^[ \t]*brain_repo[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*"/, "", v); sub(/".*$/, "", v); r = v }
    END { if (b == "true" && r != "") print r }' "$CHEZMOI_CONFIG")"
  [ -z "$r" ] || expand_tilde "$r"
}
# Empreinte de acces/connecteurs.toml et casquettes.toml : posée par le générateur,
# comparée par doctor et par brain sync pour savoir si la génération est à jour.
brain_acces_stamp() { cat "$(brain_dir)/acces/connecteurs.toml" "$(brain_dir)/casquettes.toml" 2>/dev/null | cksum; }

# Liste fusionnée : la liste locale ([[data.mcp]]) et celle du dépôt de contexte
# (acces/connecteurs.toml, module brain : .mcp_shared) ; à nom égal, le dépôt de
# contexte l'emporte. Portée « compte » : seulement déclarée, rien n'est généré.
# Un secret d'un connecteur partagé s'appelle mcp-<casquette>-<connecteur> sur tous les Mac.
MCP_JQ_DEFS='
  def strs: if type == "array" then map(select(type == "string")) else [] end;
  def obj: if type == "object" then with_entries(select(.value | type == "string")) else {} end;
  def nm: "^[a-z0-9][a-z0-9-]{0,29}$";
  def casq: ((.casquette // "") | if . == "" then "commun" else . end);
  def portee: (.portee // (if (.url // "") != "" then "distant" else "local" end));
  def secret_names: [((.secrets // {}) | obj | .[]), (.secret // empty | strings)];
  def shared_ok: select(type == "object") | casq as $c | (.name // "") as $n
    | select(($n | test(nm)) and ($c | test(nm)))
    | select((portee == "local" and ((.command // []) | strs | length) > 0) or (portee == "distant" and (.url // "") != ""))
    | select(secret_names | all(startswith("mcp-" + $c + "-" + $n)));
  def merged: ([(.mcp_shared // [])[] | shared_ok | . + {casq: casq}]) as $s
    | ($s | map(.name)) as $sn
    | [(.mcp // [])[] | select(.name as $n | ($sn | index($n)) == null) | . + {casq: "commun"}] + $s;
'
# mcp_shared_problems → « nom<TAB>raison » pour chaque connecteur partagé refusé
mcp_shared_problems() { # mcp_shared_problems ÉTAT
  jq -r "$MCP_JQ_DEFS"'
    (.mcp_shared // [])[] | select(type == "object") | casq as $c | (.name // "") as $n
    | (if ($n | test(nm)) | not then "nom invalide"
       elif ($c | test(nm)) | not then "casquette invalide « \($c) »"
       elif portee == "compte" then empty
       elif portee == "local" and ((.command // []) | strs | length) == 0 then "portée local sans command"
       elif portee == "distant" and (.url // "") == "" then "portée distant sans url"
       elif portee != "local" and portee != "distant" then "portée inconnue « \(portee) » (local, distant ou compte)"
       elif (secret_names | all(startswith("mcp-" + $c + "-" + $n))) | not then "secret à nommer mcp-\($c)-\($n)…"
       else empty end) as $why
    | select($why != null) | "\($n)\t\($why)"' "$1"
}
# ── Trousseau macOS ──────────────────────────────────────────────────────────
# Sans casquettes : un seul trousseau, DOTFILES_KEYCHAIN (work-secrets).
# Avec (ADR 0004 § 2) : un trousseau par casquette (secrets-<casquette>) et
# secrets-commun. work-secrets reste lu en dernier, le temps de la migration
# (secret migrate). Tout accès passe par kc_get / kc_set / kc_del : un
# équivalent Linux n'aurait qu'à remplacer les fonctions _kc_*_in.
kc_file()   { printf 'secrets-%s.keychain-db' "$1"; }   # kc_file CASQUETTE
kc_path()   { printf '%s/Library/Keychains/%s' "$HOME" "${1:-$DOTFILES_KEYCHAIN}"; }
kc_exists() { [ -f "$(kc_path "${1:-}")" ]; }
kc_service(){ printf '%s:%s' "$DOTFILES_SERVICE_PREFIX" "$1"; }
# Référence d'un secret : NOM, ou CASQUETTE/NOM (avec le module brain)
valid_secret_ref() {
  case "$1" in
    */*) valid_name "${1%%/*}" && valid_name "${1#*/}" ;;
    *) valid_name "$1" ;;
  esac
}

# kc_targets RÉF → « trousseau<TAB>nom » à essayer, dans l'ordre (le premier
# existant reçoit les écritures) :
#   CASQUETTE/NOM          → secrets-CASQUETTE
#   compte d'une casquette, sign-<compte>, mcp-<casquette>-… → cette casquette
#   autre compte, ou sa clé de signature → secrets-commun
#   autre nom              → la casquette du dossier courant, puis secrets-commun
# et toujours work-secrets en dernier (secrets pas encore migrés).
kc_targets() {
  local ref="$1" c="" n="$1" acc
  if ! casquettes_active; then
    case "$ref" in */*) return 1 ;; esac
    printf '%s\t%s\n' "$DOTFILES_KEYCHAIN" "$ref"; return 0
  fi
  case "$ref" in */*) c="${ref%%/*}"; n="${ref#*/}"; casquette_known "$c" || return 1 ;; esac
  if [ -z "$c" ]; then
    acc="${n#sign-}"; acc="$(secret_base "$acc")"
    c="$(casquette_owner "$acc")"
    if [ -z "$c" ]; then
      case "$n" in mcp-*-*) acc="${n#mcp-}"; acc="${acc%%-*}"; casquette_known "$acc" && c="$acc" ;; esac
    fi
    if [ -z "$c" ] && [ -n "$(account_field "$acc" 1)" ]; then c=commun; fi
  fi
  if [ -n "$c" ]; then
    printf '%s\t%s\n' "$(kc_file "$c")" "$n"
  else
    c="$(casquette_here)"
    [ "$c" = commun ] || printf '%s\t%s\n' "$(kc_file "$c")" "$n"
    printf '%s\t%s\n' "$(kc_file commun)" "$n"
  fi
  printf '%s\t%s\n' "$DOTFILES_KEYCHAIN" "$n"
}
# kc_write_target RÉF → « trousseau<TAB>nom » qui reçoit l'écriture : le premier
# trousseau existant ; work-secrets s'il n'en existe aucun autre.
kc_write_target() {
  local kc n
  while IFS="$(printf '\t')" read -r kc n; do
    [ -n "$kc" ] || continue
    if [ "$kc" = "$DOTFILES_KEYCHAIN" ] || kc_exists "$kc"; then printf '%s\t%s\n' "$kc" "$n"; return 0; fi
  done <<EOF
$(kc_targets "$1")
EOF
  return 1
}

# Une entrée par secret, identifiée par (service = dotfiles:NOM, compte = NOM).
# Le compte est toujours le nom : `-U` met donc à jour la même entrée, sans
# doublon possible, et sans rien supprimer avant d'avoir écrit (un échec
# d'écriture ne fait pas perdre l'ancien jeton).
# Les anciennes versions rangeaient le login comme compte : kc_get les lit en
# secours tant qu'aucune entrée canonique n'existe ; kc_del_all les efface.

# _kc_set_in TROUSSEAU NOM JETON [MODE] — passe par `security -i` (stdin) : le jeton
# n'apparaît jamais dans la liste des processus. Champs validés sans espace ni guillemet.
# MODE : vide = met à jour en gardant les droits d'accès de l'entrée (nouvelle entrée :
#   `security` de confiance, donc lisible sans invite tant que le trousseau est ouvert) ;
#   confirm = aucune application de confiance, macOS demande une confirmation à chaque
#   lecture ; trusted = revient à `security` de confiance. Changer de mode recrée l'entrée
#   (les droits d'accès ne se modifient pas à la mise à jour).
_kc_set_in() {
  local trust='-T /usr/bin/security' i=0
  valid_name "$2" && valid_token "$3" || return 1
  case "${4:-}" in
    confirm) trust='-T ""' ;;
    ""|trusted) ;;
    *) return 1 ;;
  esac
  if [ -n "${4:-}" ]; then while [ $i -lt 20 ] && _kc_del_in "$1" "$2"; do i=$((i + 1)); done; fi
  printf 'add-generic-password -U -a %s -s %s %s -w %s %s\n' \
    "$2" "$(kc_service "$2")" "$trust" "$3" "$1" \
    | "$SECURITY_BIN" -i >/dev/null
}
_kc_get_in() {
  "$SECURITY_BIN" find-generic-password -s "$(kc_service "$2")" -a "$2" -w "$1" 2>/dev/null \
    || "$SECURITY_BIN" find-generic-password -s "$(kc_service "$2")" -w "$1" 2>/dev/null
}
# _kc_has_in TROUSSEAU NOM — l'entrée existe-t-elle ? Sans lire le jeton : jamais d'invite, même verrouillé.
# Une seule recherche par service : elle trouve aussi une entrée posée à la main avec un autre compte
# (même tolérance que _kc_get_in), et un secret absent coûte un appel au lieu de deux (#120).
_kc_has_in() { "$SECURITY_BIN" find-generic-password -s "$(kc_service "$2")" "$1" >/dev/null 2>&1; }
_kc_del_in() { "$SECURITY_BIN" delete-generic-password -s "$(kc_service "$2")" "$1" >/dev/null 2>&1; }

# kc_set RÉF JETON [MODE] — écrit dans le trousseau cible (MODE : voir _kc_set_in) ;
# si c'est celui d'une casquette, l'ancienne copie de work-secrets est ensuite effacée (après relecture).
kc_set() {
  local t kc n
  valid_secret_ref "$1" && valid_token "$2" || return 1
  t="$(kc_write_target "$1")" || return 1
  kc="${t%%	*}"; n="${t#*	}"
  _kc_set_in "$kc" "$n" "$2" "${3:-}" || return 1
  if [ "$kc" != "$DOTFILES_KEYCHAIN" ] && [ "$(_kc_get_in "$kc" "$n")" = "$2" ]; then
    local i=0; while [ $i -lt 20 ] && _kc_del_in "$DOTFILES_KEYCHAIN" "$n"; do i=$((i + 1)); done
  fi
  return 0
}
kc_get() {
  local kc n
  while IFS="$(printf '\t')" read -r kc n; do
    [ -n "$kc" ] || continue
    [ "$kc" = "$DOTFILES_KEYCHAIN" ] || kc_exists "$kc" || continue
    _kc_get_in "$kc" "$n" && return 0
  done <<EOF
$(kc_targets "$1")
EOF
  return 1
}
# kc_is_locked TROUSSEAU — code 0 si le trousseau est verrouillé. Sans jamais afficher d'invite
# (interaction désactivée, lecture de l'état seul). Code 1 : ouvert ; 2 : état inconnu.
# DOTFILES_KC_LOCKED_CMD : commande de remplacement (tests), appelée avec le chemin du trousseau.
kc_is_locked() {
  local path; path="$(kc_path "$1")"
  if [ -n "${DOTFILES_KC_LOCKED_CMD:-}" ]; then $DOTFILES_KC_LOCKED_CMD "$path"; return; fi
  command -v python3 >/dev/null 2>&1 || return 2
  python3 - "$path" <<'PY'
import ctypes, sys
try:
    sec = ctypes.CDLL("/System/Library/Frameworks/Security.framework/Security")
    sec.SecKeychainSetUserInteractionAllowed(ctypes.c_ubyte(0))
    ref, st = ctypes.c_void_p(), ctypes.c_uint32()
    if sec.SecKeychainOpen(sys.argv[1].encode(), ctypes.byref(ref)) != 0 or sec.SecKeychainGetStatus(ref, ctypes.byref(st)) != 0:
        sys.exit(2)
    sys.exit(1 if st.value & 1 else 0)   # bit 1 = kSecUnlockStateStatus
except Exception:
    sys.exit(2)
PY
}
# kc_where RÉF → le trousseau où le secret a été trouvé
kc_where() {
  local kc n
  while IFS="$(printf '\t')" read -r kc n; do
    [ -n "$kc" ] || continue
    [ "$kc" = "$DOTFILES_KEYCHAIN" ] || kc_exists "$kc" || continue
    _kc_get_in "$kc" "$n" >/dev/null && { printf '%s\n' "$kc"; return 0; }
  done <<EOF
$(kc_targets "$1")
EOF
  return 1
}
# kc_del RÉF — efface une entrée, dans le premier trousseau qui en a une
kc_del() {
  local kc n
  while IFS="$(printf '\t')" read -r kc n; do
    [ -n "$kc" ] || continue
    [ "$kc" = "$DOTFILES_KEYCHAIN" ] || kc_exists "$kc" || continue
    _kc_del_in "$kc" "$n" && return 0
  done <<EOF
$(kc_targets "$1")
EOF
  return 1
}
# Supprime toutes les entrées d'un secret (y compris les anciennes) ; code 0 si au moins une
kc_del_all() {
  local n=0
  while [ $n -lt 20 ] && kc_del "$1"; do n=$((n + 1)); done
  [ $n -gt 0 ]
}

# Clé de signature des commits d'un compte git (dotfiles sign on <compte>)
sign_key() { printf '%s/.ssh/dotfiles-sign-%s' "$HOME" "$1"; }

# Un jeton ne doit contenir ni espace, ni guillemet, ni antislash
valid_token() {
  [ -n "$1" ] || return 1
  case "$1" in *[[:space:]]*|*'"'*|*'\'*) return 1 ;; esac
  return 0
}

# ── Registre des expirations (aucun secret dedans) ───────────────────────────
# Format TSV : nom <TAB> expiration (AAAA-MM-JJ ou none) <TAB> mis à jour le <TAB> confirm (ou vide)
# « confirm » : jeton lu seulement après confirmation de macOS (secret set --confirm).
# expiry_set NOM EXP [confirm|-] : sans 3e argument, le mode actuel est conservé ; « - » l'efface.
expiry_set() {
  local name="$1" exp="$2" tmp mode="${3:-}"
  mkdir -p "$DOTFILES_STATE_DIR"
  tmp="$(mktemp "$DOTFILES_STATE_DIR/.expiry.XXXXXX")"
  [ -n "$mode" ] || mode="$(expiry_confirm "$name")"
  [ "$mode" = - ] && mode=""
  [ -f "$DOTFILES_EXPIRY_FILE" ] && awk -F'\t' -v n="$name" '$1 != n' "$DOTFILES_EXPIRY_FILE" > "$tmp"
  printf '%s\t%s\t%s\t%s\n' "$name" "$exp" "$(today)" "$mode" >> "$tmp"
  sort -o "$tmp" "$tmp" && mv "$tmp" "$DOTFILES_EXPIRY_FILE"
}
# expiry_confirm NOM → « confirm » si le jeton demande une confirmation à chaque lecture
expiry_confirm() {
  [ -f "$DOTFILES_EXPIRY_FILE" ] || return 0
  awk -F'\t' -v n="$1" '$1 == n && $4 == "confirm" { print $4 }' "$DOTFILES_EXPIRY_FILE"
}
# Délai de verrouillage automatique des trousseaux dotfiles, en minutes (secret timeout)
DOTFILES_KC_DEFAULT_MIN=15
kc_timeout_min() {
  local f="$DOTFILES_CONFIG_DIR/keychain-timeout" m=""
  [ -f "$f" ] && m="$(head -1 "$f")"
  case "$m" in ''|*[!0-9]*) m="$DOTFILES_KC_DEFAULT_MIN" ;; esac
  printf '%s' "$m"
}
# token_host_info TYPE HÔTE < JETON — ce que l'hébergeur dit du jeton (#207) :
# « expiration<TAB>droits » (AAAA-MM-JJ ou vide ; droits séparés par des virgules, vide si
# l'hébergeur ne les donne pas). Code 1 : jeton refusé, hôte injoignable ou type non géré.
# GitLab : expiration « none » quand le jeton n'en a pas (l'hébergeur le dit).
token_host_info() {
  local type="$1" host="$2" tok head body ep exp scopes
  IFS= read -r tok || [ -n "$tok" ] || return 1
  case "$type" in
    github)
      if [ -z "$host" ] || [ "$host" = github.com ]; then ep="https://api.github.com/user"; else ep="https://$host/api/v3/user"; fi
      head="$(printf 'Authorization: Bearer %s\n' "$tok" | curl -s -o /dev/null -D - --max-time 5 -H @- "$ep" 2>/dev/null | tr -d '\r')"
      [ "$(printf '%s\n' "$head" | awk 'NR == 1 { print $2 }')" = 200 ] || return 1
      exp="$(printf '%s\n' "$head" | awk -F': ' 'tolower($1) == "github-authentication-token-expiration" { print substr($2, 1, 10) }')"
      scopes="$(printf '%s\n' "$head" | awk -F': ' 'tolower($1) == "x-oauth-scopes" { gsub(/ /, "", $2); print $2 }')" ;;
    gitlab)
      body="$(printf 'PRIVATE-TOKEN: %s\n' "$tok" | curl -sf --max-time 5 -H @- "https://$host/api/v4/personal_access_tokens/self" 2>/dev/null)" || return 1
      exp="$(printf '%s' "$body" | jq -r 'if has("expires_at") then (.expires_at // "none") else "" end' 2>/dev/null)" || return 1
      scopes="$(printf '%s' "$body" | jq -r '(.scopes // []) | join(",")' 2>/dev/null)" ;;
    *) return 1 ;;
  esac
  printf '%s\t%s\n' "$exp" "$scopes"
}
# wide_scopes TYPE DROITS — les droits plus larges que ce dont git a besoin (pour un avertissement)
wide_scopes() {
  local s w="" IFS=,
  for s in $2; do
    case "$1:$s" in
      github:delete_repo|github:admin:*|github:site_admin|gitlab:api|gitlab:sudo|gitlab:admin_mode) w="$w${w:+, }$s" ;;
    esac
  done
  printf '%s' "$w"
}

# ── Journal d'accès aux jetons (#208) : qui a fait lire quel jeton, jamais la valeur ──
# Une ligne par lecture par un assistant : date <TAB> jeton <TAB> appelant (humain, claude,
# opencode…) <TAB> usage <TAB> dossier. Gardé 30 jours. DOTFILES_NO_ACCESS_LOG=1 : rien n'est noté.
DOTFILES_ACCESS_LOG="$DOTFILES_STATE_DIR/acces.log"
access_log() { # access_log JETON USAGE
  [ -z "${DOTFILES_NO_ACCESS_LOG:-}" ] || return 0
  local who d; who="$(caller_agent)"; d="$(pwd -P 2>/dev/null || pwd)"
  mkdir -p "$DOTFILES_STATE_DIR" 2>/dev/null || return 0
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$1" "${who:-humain}" "$(printf '%s' "$2" | tr '\t\n' '  ')" \
    "$(printf '%s' "$d" | tr '\t\n' '  ')" >> "$DOTFILES_ACCESS_LOG" 2>/dev/null
  access_log_prune
  return 0
}
access_log_prune() { # au plus une fois par jour : garde les 30 derniers jours
  local today lim tmp mark="$DOTFILES_STATE_DIR/acces.pruned"
  today="$(date +%Y-%m-%d)"
  [ "$(cat "$mark" 2>/dev/null)" != "$today" ] || return 0
  printf '%s\n' "$today" > "$mark" 2>/dev/null
  lim="$(date -v-30d +%Y-%m-%d 2>/dev/null || date -d '30 days ago' +%Y-%m-%d 2>/dev/null)" || return 0
  tmp="$(mktemp "$DOTFILES_STATE_DIR/.acces.XXXXXX" 2>/dev/null)" || return 0
  if awk -F'\t' -v lim="$lim" 'substr($1, 1, 10) >= lim' "$DOTFILES_ACCESS_LOG" > "$tmp" 2>/dev/null; then mv "$tmp" "$DOTFILES_ACCESS_LOG"; else rm -f "$tmp"; fi
}

expiry_get() {
  [ -f "$DOTFILES_EXPIRY_FILE" ] || return 0
  awk -F'\t' -v n="$1" '$1 == n { print $2 }' "$DOTFILES_EXPIRY_FILE"
}
expiry_del() {
  [ -f "$DOTFILES_EXPIRY_FILE" ] || return 0
  local tmp; tmp="$(mktemp "$DOTFILES_STATE_DIR/.expiry.XXXXXX")"
  awk -F'\t' -v n="$1" '$1 != n' "$DOTFILES_EXPIRY_FILE" > "$tmp" && mv "$tmp" "$DOTFILES_EXPIRY_FILE"
}

# need_arg OPTION "$@" — échoue proprement si une option n'a pas de valeur
# (sinon `shift 2` échoue et la boucle d'analyse tourne sans fin)
need_arg() { [ $# -ge 3 ] || die "Option $1 : valeur manquante"; }

# ── Lecture de la config chezmoi (format écrit par `dotfiles`) ───────────────
# Sortie TSV : name type host login email fullname region url link env tools sign models model
toml_accounts() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  awk -v q="'" '
    function val(s,   c, i) {
      sub(/^[^=]*=[ \t]*/, "", s)
      c = substr(s, 1, 1)
      if (c == "\"" || c == q) { s = substr(s, 2); i = index(s, c); if (i) s = substr(s, 1, i - 1) }
      else { sub(/[ \t]*(#.*)?$/, "", s) }
      return s
    }
    function flush() {
      if (inacc && r["name"] != "")
        printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", r["name"], r["type"], r["host"], r["login"], r["email"], r["fullname"], r["region"], r["url"], r["link"], r["env"], r["tools"], r["sign"], r["models"], r["model"]
      split("", r); inacc = 0
    }
    /^[ \t]*\[/ { flush(); if ($0 ~ /^[ \t]*\[\[[ \t]*data\.accounts[ \t]*\]\]/) inacc = 1; next }
    inacc && /^[ \t]*[A-Za-z_]+[ \t]*=/ { k = $0; sub(/^[ \t]*/, "", k); sub(/[ \t]*=.*$/, "", k); r[k] = val($0) }
    END { flush() }
  ' "$CHEZMOI_CONFIG"
}

# toml_sections PRÉFIXE CHAMP… — lit les tables [data.<préfixe>.<clé>]
# Sortie TSV : clé puis les champs demandés, dans l'ordre
toml_sections() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  local prefix="$1"; shift
  awk -v q="'" -v prefix="$prefix" -v fields="$*" '
    function val(s,   c, i) {
      sub(/^[^=]*=[ \t]*/, "", s)
      c = substr(s, 1, 1)
      if (c == "\"" || c == q) { s = substr(s, 2); i = index(s, c); if (i) s = substr(s, 1, i - 1) }
      else { sub(/[ \t]*(#.*)?$/, "", s) }
      return s
    }
    function flush(   i, line) {
      if (key != "") { line = key; for (i = 1; i <= nf; i++) line = line "\t" r[f[i]]; print line }
      split("", r); key = ""
    }
    BEGIN { nf = split(fields, f, " ") }
    /^[ \t]*\[/ {
      flush()
      t = $0
      if (sub("^[ \t]*\\[[ \t]*data\\." prefix "\\.", "", t) && t ~ /^[A-Za-z0-9_-]+[ \t]*\]/) {
        sub(/[ \t]*\].*$/, "", t); key = t
      }
      next
    }
    key != "" && /^[ \t]*[A-Za-z_]+[ \t]*=/ { k = $0; sub(/^[ \t]*/, "", k); sub(/[ \t]*=.*$/, "", k); r[k] = val($0) }
    END { flush() }
  ' "$CHEZMOI_CONFIG"
}
toml_tools()    { toml_sections tools profile account model region models small_model input_limit cache; }  # tool profile account model region models small_model input_limit cache
toml_runtimes() { toml_sections runtimes version; }                      # runtime version

# ── Langages gérés par mise (dotfiles runtime) ───────────────────────────────
# Une ligne par langage, champs séparés par « | » :
#   nom | version suggérée | lit les fichiers de version des projets (o/n) | prérequis | binaire | question | indication
# Sans version suggérée, la version est facultative (le projet décide). Ajouter un langage : une ligne ici.
DOTFILES_RUNTIMES='node|lts|o||node|Version par défaut (lts, 22, 24…)|
yarn||o|node|yarn|Version hors projet (ex. 1 ou 4 ; vide = aucune)|Dans chaque projet, la version vient du champ « packageManager » du package.json.
pnpm||o|node|pnpm|Version hors projet (ex. 1 ou 4 ; vide = aucune)|Dans chaque projet, la version vient du champ « packageManager » du package.json.
python|3.13|o||python|Version par défaut (3.12, 3.13…)|Dans chaque projet, le fichier .python-version (ou mise.toml) l'"'"'emporte.
uv|latest|n||uv|Version (latest ou un numéro)|
rust|stable|o||cargo|Version (stable, 1.85…)|Dans chaque projet, rust-toolchain.toml (ou mise.toml) l'"'"'emporte.
bun|latest|o||bun|Version (latest ou un numéro)|Dans chaque projet, .bun-version (ou mise.toml) l'"'"'emporte.'
# ── Versions minimales des outils dont dotfiles écrit les formats (#203) ──────
# programme|version minimale|paquet Homebrew|ce qui ne marche pas en dessous. Une ligne seulement
# quand une raison est connue et sourcée (notes de version) ; doctor les vérifie.
DOTFILES_MIN_VERSIONS='opencode|2.2.3|opencode|les garde-fous globaux (policies), qu’un projet ne peut pas lever
claude|1.0.62|claude-code|le hook SessionStart, qui charge la mémoire du module brain'
# version_of PROGRAMME : premier numéro x.y[.z] de « PROGRAMME --version » (vide si illisible)
version_of() { "$1" --version 2>/dev/null | head -5 | grep -Eo '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1; }
# version_lt A B : code 0 si A < B (numéros comparés champ par champ)
version_lt() {
  awk -v a="$1" -v b="$2" 'BEGIN { n = split(a, x, "."); m = split(b, y, "."); if (m > n) n = m
    for (i = 1; i <= n; i++) { if (x[i] + 0 < y[i] + 0) exit 0; if (x[i] + 0 > y[i] + 0) exit 1 }; exit 1 }'
}

runtime_names() { printf '%s\n' "$DOTFILES_RUNTIMES" | cut -d'|' -f1; }
runtime_known() { runtime_names | grep -qxF -- "$1"; }
runtime_field() { printf '%s\n' "$DOTFILES_RUNTIMES" | awk -F'|' -v k="$1" -v n="$2" '$1 == k { print $n; exit }'; }   # runtime_field nom N


# ── Réglages macOS déclarés (#217, ADR 0013) ─────────────────────────────────
# nom|domaine|clé|type (bool, int, float, string)|appli à relancer|description. Un petit catalogue
# de réglages nommés en français ; la valeur voulue est dans [data.prefs] de chezmoi.toml.
DOTFILES_PREFS='dock.taille|com.apple.dock|tilesize|int|Dock|Taille des icônes du Dock (16 à 128)
dock.masquer|com.apple.dock|autohide|bool|Dock|Masquer le Dock automatiquement
dock.recents|com.apple.dock|show-recents|bool|Dock|Apps récentes dans le Dock
dock.position|com.apple.dock|orientation|string|Dock|Position du Dock (bottom, left, right)
bureaux.reordonner|com.apple.dock|mru-spaces|bool|Dock|Réordonner les bureaux selon l’usage (Mission Control)
finder.extensions|NSGlobalDomain|AppleShowAllExtensions|bool|Finder|Afficher toutes les extensions
finder.caches|com.apple.finder|AppleShowAllFiles|bool|Finder|Afficher les fichiers cachés
finder.chemin|com.apple.finder|ShowPathbar|bool|Finder|Barre du chemin dans le Finder
finder.etat|com.apple.finder|ShowStatusBar|bool|Finder|Barre d’état dans le Finder
clavier.repetition|NSGlobalDomain|KeyRepeat|int||Vitesse de répétition des touches (2 = très rapide ; effet à la prochaine session)
clavier.delai|NSGlobalDomain|InitialKeyRepeat|int||Délai avant répétition (15 = court ; effet à la prochaine session)
clavier.accents|NSGlobalDomain|ApplePressAndHoldEnabled|bool||Accents par appui long (non : la touche se répète)
captures.dossier|com.apple.screencapture|location|string|SystemUIServer|Dossier des captures d’écran
captures.format|com.apple.screencapture|type|string|SystemUIServer|Format des captures (png, jpg, pdf…)
captures.ombre|com.apple.screencapture|disable-shadow|bool|SystemUIServer|Captures de fenêtre sans ombre
terminal.habillage|com.apple.Terminal|Default Window Settings|terminal||Terminal aux couleurs de la charte (clair, sombre, auto, non)'
pref_names() { printf '%s\n' "$DOTFILES_PREFS" | cut -d'|' -f1; }
pref_known() { pref_names | grep -qxF -- "$1"; }
pref_field() { printf '%s\n' "$DOTFILES_PREFS" | awk -F'|' -v k="$1" -v n="$2" '$1 == k { print $n; exit }'; }
# pref_norm NOM VALEUR → valeur canonique (bool : true/false), code 1 si invalide pour son type
pref_norm() {
  case "$(pref_field "$1" 4)" in
    bool) case "$2" in oui|o|yes|true|1|on|vrai) echo true ;; non|n|no|false|0|off|faux) echo false ;; *) return 1 ;; esac ;;
    int) case "$2" in ''|*[!0-9]*) return 1 ;; *) echo "$2" ;; esac ;;
    float) printf '%s' "$2" | grep -Eq '^[0-9]+([.][0-9]+)?$' && echo "$2" ;;
    string) [ -n "$2" ] && valid_text "$2" && echo "$2" ;;
    terminal) case "$2" in clair|sombre|auto|non) echo "$2" ;; oui|on) echo auto ;; off) echo non ;; *) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}
# pref_expected NOM VALEUR → la valeur attendue sur ce Mac ; terminal.habillage auto suit l'apparence de macOS
pref_expected() {
  if [ "$(pref_field "$1" 4)" = terminal ] && [ "$2" = auto ]; then
    if [ "$("${DEFAULTS_BIN:-defaults}" read -g AppleInterfaceStyle 2>/dev/null)" = Dark ]; then echo sombre; else echo clair; fi
  else expand_tilde "$2"; fi
}
# pref_read NOM → valeur actuelle, canonique ; vide si jamais réglée (défaut de macOS)
pref_read() {
  local v; v="$("${DEFAULTS_BIN:-defaults}" read "$(pref_field "$1" 2)" "$(pref_field "$1" 3)" 2>/dev/null)" || return 0
  case "$(pref_field "$1" 4)" in
    bool) case "$v" in 1|true|YES) echo true ;; *) echo false ;; esac ;;
    terminal) case "$v" in "dotfiles clair") echo clair ;; "dotfiles sombre") echo sombre ;; *) echo non ;; esac ;;
    *) printf '%s\n' "$v" ;;
  esac
}
# pref_write NOM VALEUR_CANONIQUE : écrit avec defaults, puis relance l'appli qui la lit
pref_write() {
  local t app; t="$(pref_field "$1" 4)"; app="$(pref_field "$1" 5)"
  [ "$t" != terminal ] || { terminal_habillage "$(pref_expected "$1" "$2")"; return; }
  "${DEFAULTS_BIN:-defaults}" write "$(pref_field "$1" 2)" "$(pref_field "$1" 3)" "-$t" "$(expand_tilde "$2")" || return 1
  [ -z "$app" ] || { command -v killall >/dev/null 2>&1 && killall "$app" >/dev/null 2>&1; } || true
}
# terminal_habillage clair|sombre|non (#236) : profils « dotfiles clair » et « dotfiles sombre » (16 couleurs de
# la charte, terminal-profil.py) importés dans le Terminal (open : une fenêtre s'ouvre à l'import), puis choisis
# par défaut et au démarrage. non : retour au profil Basique de macOS (les profils importés restent).
terminal_habillage() {
  local d="$DOTFILES_CONFIG_DIR/terminal" p f
  if [ "$1" = non ]; then p="Basic"
  else
    p="dotfiles $1"
    python3 "${DOTFILES_LIB:-$HOME/.local/lib/dotfiles}/terminal-profil.py" "$d" >/dev/null || return 1
    "${DEFAULTS_BIN:-defaults}" read com.apple.Terminal "Window Settings" 2>/dev/null | grep -q "\"$p\" *=" \
      || { for f in "$d"/*.terminal; do command -v open >/dev/null 2>&1 && open "$f" >/dev/null 2>&1; done; }
  fi
  "${DEFAULTS_BIN:-defaults}" write com.apple.Terminal "Default Window Settings" -string "$p" \
    && "${DEFAULTS_BIN:-defaults}" write com.apple.Terminal "Startup Window Settings" -string "$p"
}
# Réglages déclarés ([data.prefs] de chezmoi.toml) → TSV nom<TAB>valeur
prefs_declared() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  awk '
    /^[ \t]*\[/ { t = $0; gsub(/[ \t]/, "", t); inp = (t == "[data.prefs]"); next }
    inp && /=/ { k = $0; sub(/[ \t]*=.*/, "", k); gsub(/^[ \t"]+|[ \t"]+$/, "", k)
                 v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]*(#.*)?$/, "", v); gsub(/^"|"$/, "", v); print k "\t" v }' "$CHEZMOI_CONFIG"
}
# pref_cfg_set NOM [VALEUR] : déclare (ou, sans valeur, retire) le réglage dans [data.prefs]
pref_cfg_set() {
  local tmp; tmp="$(mktemp "$CHEZMOI_CONFIG.XXXXXX")" || return 1
  cp "$CHEZMOI_CONFIG" "$CHEZMOI_CONFIG.bak"
  awk -v k="$1" -v v="${2-}" -v set="$#" '
    function line() { return "\"" k "\" = \"" v "\"" }
    /^[ \t]*\[/ { if (inp && set == 2 && !done) { print line(); done = 1 }
                  t = $0; gsub(/[ \t]/, "", t); inp = (t == "[data.prefs]"); if (inp) seen = 1; print; next }
    inp && /=/ { kk = $0; sub(/[ \t]*=.*/, "", kk); gsub(/^[ \t"]+|[ \t"]+$/, "", kk)
                 if (kk == k) { if (set == 2 && !done) { print line(); done = 1 }; next } }
    { print }
    END { if (set == 2 && !done) { if (!seen) print "\n[data.prefs]"; print line() } }' "$CHEZMOI_CONFIG" > "$tmp" && mv "$tmp" "$CHEZMOI_CONFIG"
}
# Écarts : réglages déclarés dont la valeur actuelle diffère → TSV nom<TAB>voulu<TAB>actuel
prefs_drift() {
  local n v cur
  while IFS="$(printf '\t')" read -r n v; do
    [ -n "$n" ] && pref_known "$n" || continue
    cur="$(pref_read "$n")"; [ "$cur" = "$(pref_expected "$n" "$v")" ] || printf '%s\t%s\t%s\n' "$n" "$v" "${cur:-(défaut de macOS)}"
  done <<EOF_PREFS
$(prefs_declared)
EOF_PREFS
}

# ── Catalogue d'outils ([[data.apps]]) ────────────────────────────────────────
DOTFILES_SOCLE="${DOTFILES_SOCLE:-$DOTFILES_CONFIG_DIR/Brewfile.socle}"
DOTFILES_BREWFILE="$DOTFILES_CONFIG_DIR/Brewfile"

# Nom Homebrew : formule (éventuellement « tap/dépôt/nom »), cask, version (@)
valid_app()    { printf '%s' "$1" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9@._+-]*(/[A-Za-z0-9@._+-]+){0,2}$'; }
valid_source() { case "$1" in brew|cask|npm|pypi|cargo) return 0 ;; *) return 1 ;; esac; }
DOTFILES_MISE_APPS="$HOME/.config/mise/conf.d/50-apps.toml"

# Listes [[data.<liste>]] de couples (source, nom) : apps (catalogue), ignored (ignorés)
# toml_items LISTE → TSV : source nom
toml_items() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  awk -v q="'" -v list="$1" '
    function val(s,   c, i) {
      sub(/^[^=]*=[ \t]*/, "", s)
      c = substr(s, 1, 1)
      if (c == "\"" || c == q) { s = substr(s, 2); i = index(s, c); if (i) s = substr(s, 1, i - 1) }
      else { sub(/[ \t]*(#.*)?$/, "", s) }
      return s
    }
    function flush() { if (inl && n != "") printf "%s\t%s\n", (src == "" ? "brew" : src), n; inl = 0; n = ""; src = "" }
    /^[ \t]*\[/ { flush(); t = $0; gsub(/[ \t]/, "", t); if (t == "[[data." list "]]") inl = 1; next }
    inl && /^[ \t]*name[ \t]*=/   { n = val($0) }
    inl && /^[ \t]*source[ \t]*=/ { src = val($0) }
    END { flush() }
  ' "$CHEZMOI_CONFIG"
}
# Serveurs MCP ([[data.mcp]]) → TSV : nom, commande (lisible), adresse,
# secrets du trousseau (séparés par des virgules), variables (noms), outils
toml_mcp() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  awk '
    function str(s,   c) { sub(/^[^=]*=[ \t]*/, "", s); sub(/^"/, "", s); sub(/"[ \t]*$/, "", s); gsub(/\\"/, "\"", s); gsub(/\\\\/, "\\", s); return s }
    function list(s) { sub(/^[^=]*=[ \t]*\[/, "", s); sub(/\][ \t]*$/, "", s); gsub(/"[ \t]*,[ \t]*"/, "\001", s); sub(/^[ \t]*"/, "", s); sub(/"[ \t]*$/, "", s); gsub(/\\"/, "\"", s); gsub(/\001/, " ", s); return s }
    function vals(s,   out) { out = ""; while (match(s, /"mcp-[a-z0-9-]+"/)) { out = out (out == "" ? "" : ",") substr(s, RSTART + 1, RLENGTH - 2); s = substr(s, RSTART + RLENGTH) } return out }
    function keys(s,   out, k) { sub(/^[^=]*=[ \t]*\{/, "", s); out = ""
      while (match(s, /[A-Za-z_][A-Za-z0-9_]*[ \t]*=/)) { k = substr(s, RSTART, RLENGTH); sub(/[ \t]*=$/, "", k); out = out (out == "" ? "" : ",") k
        s = substr(s, RSTART + RLENGTH); if (match(s, /^[ \t]*"([^"\\]|\\.)*"/)) s = substr(s, RSTART + RLENGTH) }
      return out }
    function flush() { if (inl && r["name"] != "") printf "%s\t%s\t%s\t%s\t%s\t%s\n", r["name"], r["command"], r["url"], r["secrets"], r["vars"], r["tools"]; split("", r); inl = 0 }
    /^[ \t]*\[/ { flush(); t = $0; gsub(/[ \t]/, "", t); if (t == "[[data.mcp]]") inl = 1; next }
    !inl { next }
    /^[ \t]*name[ \t]*=/    { r["name"] = str($0) }
    /^[ \t]*url[ \t]*=/     { r["url"] = str($0) }
    /^[ \t]*command[ \t]*=/ { r["command"] = list($0) }
    /^[ \t]*tools[ \t]*=/   { r["tools"] = list($0); gsub(/ /, ",", r["tools"]) }
    /^[ \t]*secrets?[ \t]*=/ { v = vals($0); r["secrets"] = r["secrets"] (r["secrets"] == "" || v == "" ? "" : ",") v }
    /^[ \t]*vars[ \t]*=/    { r["vars"] = keys($0) }
    END { flush() }
  ' "$CHEZMOI_CONFIG"
}
# mcp-remote (serveurs MCP distants à en-tête) : version épinglée, car il reçoit
# le jeton. La monter volontairement, après lecture du changelog.
DOTFILES_MCP_REMOTE="mcp-remote@0.18.1"
# Chaîne TOML entre guillemets (antislash et guillemet échappés)
toml_quote() { printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }
toml_apps()    { toml_items apps; }
toml_ignored() { toml_items ignored; }

# Sortie TSV : source nom — les entrées brew/cask du socle
socle_entries() {
  [ -f "$DOTFILES_SOCLE" ] || return 0
  awk -F'"' '/^[ \t]*(brew|cask)[ \t]+"/ { k = $1; gsub(/[ \t]/, "", k); print k "\t" $2 }' "$DOTFILES_SOCLE"
}

# toml_add_item LISTE SOURCE NOM
toml_add_item() {
  { printf '\n[[data.%s]]\n' "$1"; printf 'name = "%s"\n' "$3"; printf 'source = "%s"\n' "$2"; } >> "$CHEZMOI_CONFIG"
}
toml_add_app() { toml_add_item apps "$1" "$2"; }

# toml_remove_item LISTE SOURCE NOM — retire le bloc [[data.<liste>]] correspondant
toml_remove_item() {
  local tmp
  cp "$CHEZMOI_CONFIG" "$CHEZMOI_CONFIG.bak"
  tmp="$(mktemp "${CHEZMOI_CONFIG}.XXXXXX")"
  awk -v list="$1" -v want_src="$2" -v want="$3" -v q="'" '
    function val(s,   c, i) {
      sub(/^[^=]*=[ \t]*/, "", s); c = substr(s, 1, 1)
      if (c == "\"" || c == q) { s = substr(s, 2); i = index(s, c); if (i) s = substr(s, 1, i - 1) }
      else sub(/[ \t]*(#.*)?$/, "", s)
      return s
    }
    function flush() {
      if (!(inl && n == want && (src == "" ? "brew" : src) == want_src)) printf "%s", buf
      buf = ""; inl = 0; n = ""; src = ""
    }
    /^[ \t]*\[/ { flush(); t = $0; gsub(/[ \t]/, "", t); inl = (t == "[[data." list "]]") }
    inl && /^[ \t]*name[ \t]*=/   { n = val($0) }
    inl && /^[ \t]*source[ \t]*=/ { src = val($0) }
    { buf = buf $0 "\n" }
    END { flush() }
  ' "$CHEZMOI_CONFIG" > "$tmp" && mv "$tmp" "$CHEZMOI_CONFIG"
}
toml_remove_app() { toml_remove_item apps "$1" "$2"; }

account_field() { # account_field NOM N°COLONNE
  toml_accounts | awk -F'\t' -v n="$1" -v c="$2" '$1 == n { print $c; exit }'
}
account_exists() { [ -n "$(account_field "$1" 1)" ]; }

# Supprime un bloc de la config : toml_remove_block account NOM | mcp NOM | tools NOM | runtimes NOM
toml_remove_block() {
  local kind="$1" key="$2" tmp
  cp "$CHEZMOI_CONFIG" "$CHEZMOI_CONFIG.bak"
  tmp="$(mktemp "${CHEZMOI_CONFIG}.XXXXXX")"
  awk -v kind="$kind" -v key="$key" -v q="'" '
    function flush() { if (!drop) printf "%s", buf; buf = ""; drop = 0 }
    /^[ \t]*\[/ {
      flush()
      if (kind != "account" && kind != "mcp") {
        t = $0
        if (sub("^[ \t]*\\[[ \t]*data\\." kind "\\.", "", t)) { sub(/[ \t]*\].*$/, "", t); if (t == key) drop = 1 }
      }
      t = $0; gsub(/[ \t]/, "", t)
      inacc = (t == "[[data." (kind == "mcp" ? "mcp" : "accounts") "]]")
    }
    (kind == "account" || kind == "mcp") && inacc && /^[ \t]*name[ \t]*=/ {
      v = $0; sub(/^[^=]*=[ \t]*/, "", v); c = substr(v, 1, 1)
      if (c == "\"" || c == q) { v = substr(v, 2); i = index(v, c); if (i) v = substr(v, 1, i - 1) }
      else sub(/[ \t]*(#.*)?$/, "", v)
      if (v == key) drop = 1
    }
    { buf = buf $0 "\n" }
    END { flush() }
  ' "$CHEZMOI_CONFIG" > "$tmp" && mv "$tmp" "$CHEZMOI_CONFIG"
}

# ── Réglages simples de [data] (clé = valeur, hors sous-tables) ──────────────
# data_get CLÉ → valeur sans guillemets (vide si absente)
data_get() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  awk -v k="$1" '
    /^[ \t]*\[/ { t = $0; gsub(/[ \t]/, "", t); in_data = (t == "[data]"); next }
    in_data && $0 ~ "^[ \t]*" k "[ \t]*=" { v = $0; sub(/^[^=]*=[ \t]*/, "", v); gsub(/^"|"[ \t]*$/, "", v); sub(/[ \t]*(#.*)?$/, "", v); print v; exit }
  ' "$CHEZMOI_CONFIG"
}
# data_set CLÉ VALEUR_TOML — remplace « CLÉ = … » dans [data], ou l'ajoute juste sous [data]
data_set() {
  local tmp; tmp="$(mktemp "${CHEZMOI_CONFIG}.XXXXXX")"
  if [ -n "$(data_get "$1")" ] || grep -q "^[ \t]*$1[ \t]*=" "$CHEZMOI_CONFIG"; then
    awk -v k="$1" -v v="$2" '
      /^[ \t]*\[/ { t = $0; gsub(/[ \t]/, "", t); in_data = (t == "[data]") }
      in_data && $0 ~ "^[ \t]*" k "[ \t]*=" { print k " = " v; next }
      { print }' "$CHEZMOI_CONFIG" > "$tmp"
  else
    awk -v k="$1" -v v="$2" '{ print } /^[ \t]*\[data\][ \t]*$/ && !done { print k " = " v; done = 1 }' "$CHEZMOI_CONFIG" > "$tmp"
  fi
  mv "$tmp" "$CHEZMOI_CONFIG"
}

# ── Export / import : section [data] de la config ────────────────────────────
# Motif des jetons connus : un seul fichier (secret-pattern, une ligne d'ERE), lu aussi par
# le filtre d'historique de zsh et par dotfiles-brain. Sans le fichier, un motif minimal.
SECRET_PATTERN="$(head -1 "$(dirname "${BASH_SOURCE[0]}")/secret-pattern" 2>/dev/null)"
[ -n "$SECRET_PATTERN" ] || SECRET_PATTERN='(glpat-|github_pat_|gh[pousr]_|sk-|ABSK)[A-Za-z0-9_.=+/-]{16,}'

# data_section FICHIER — la section [data] et ses sous-tables, rien d'autre
data_section() {
  awk '
    /^[ \t]*\[/ { t = $0; gsub(/[ \t]/, "", t); keep = (t ~ /^\[\[?data[].]/) }
    keep' "$1"
}
# Le reste de la config (sourceDir, autres sections de chezmoi)
non_data_section() {
  awk '
    /^[ \t]*\[/ { t = $0; gsub(/[ \t]/, "", t); skip = (t ~ /^\[\[?data[].]/) }
    !skip' "$1" | awk 'NF { blank = 0; print; next } !blank++'   # lignes vides fusionnées
}

# import_check FICHIER — fichier lisible, avec une section [data], sans jeton
# Un export chiffré par dotfiles export --chiffre (age, phrase de passe) ?
export_encrypted() { head -c 64 "$1" 2>/dev/null | grep -qE '^(-----BEGIN AGE ENCRYPTED FILE-----|age-encryption.org/)'; }
# export_open FICHIER — déchiffre un export chiffré dans un fichier temporaire (lisible par toi seul)
# et en donne le chemin ; un export en clair est rendu tel quel. À retirer ensuite : export_close.
EXPORT_PLAIN=""
export_open() {
  [ -f "$1" ] || die "Fichier introuvable : $1"
  if ! export_encrypted "$1"; then EXPORT_PLAIN="$1"; return 0; fi
  command -v age >/dev/null 2>&1 || die "Export chiffré : age est nécessaire (brew install age)"
  local d; d="$(umask 077 && mktemp -d)" || die "Dossier temporaire impossible"
  info "  ${C_D}Export chiffré : sa phrase de passe est demandée${C_Z}" >&2
  age -d -o "$d/export.toml" "$1" </dev/tty 2>/dev/null || age -d -o "$d/export.toml" "$1" || { rm -rf "$d"; die "Déchiffrement impossible (phrase de passe ?) : rien n'a changé"; }
  EXPORT_PLAIN="$d/export.toml"
}
export_close() { case "$EXPORT_PLAIN" in */export.toml) rm -rf "$(dirname "$EXPORT_PLAIN")" ;; esac; EXPORT_PLAIN=""; }
# secret_scan FICHIER… — motifs larges de contexte.py (jetons, clés privées, JWT, « mot de passe : valeur ») ;
# affiche « fichier:ligne » du premier trouvé (code 1), rien sinon. Sans python3 : le motif des jetons seul.
secret_scan() {
  local lib; lib="$(dirname "${BASH_SOURCE[0]}")"
  if command -v python3 >/dev/null 2>&1 && [ -f "$lib/contexte.py" ]; then
    DOTFILES_LIB="$lib" python3 -I - "$lib" "$@" <<'PY_EOF'
import os, sys
sys.path.insert(0, sys.argv[1])
from contexte import SECRET_RES
def files(p):
    if os.path.isdir(p):
        for root, _, names in os.walk(p):
            for n in sorted(names):
                yield os.path.join(root, n)
    elif os.path.isfile(p):
        yield p
for arg in sys.argv[2:]:
    for path in files(arg):
        try:
            with open(path, encoding="utf-8", errors="strict") as f:
                for n, line in enumerate(f, 1):
                    if any(rx.search(line) for rx in SECRET_RES):
                        print("%s:%d" % (path, n)); sys.exit(1)
        except (UnicodeDecodeError, OSError):
            continue                                   # binaire : pas du texte à lire
PY_EOF
    return
  fi
  local hit; hit="$(grep -rnEI "$SECRET_PATTERN" "$@" 2>/dev/null | head -1 | cut -d: -f1,2)"
  [ -z "$hit" ] || { printf '%s\n' "$hit"; return 1; }
}
import_check() {
  [ -f "$1" ] || die "Fichier introuvable : $1"
  [ -n "$(data_section "$1")" ] || die "$1 n'est pas un export dotfiles (pas de section [data])"
  local hit; hit="$(secret_scan "$1")" || die "$1 contient ce qui ressemble à un secret (ligne ${hit##*:}) : import refusé"
  return 0
}

# ── Résolution du compte selon le dossier courant ────────────────────────────
# resolve_account TYPE HÔTE  (chacun peut être vide = pas de filtre)
# Sortie : name<TAB>type<TAB>host<TAB>login<TAB>dir
# Règle : le dossier de compte le plus spécifique qui contient le dossier courant ;
# à défaut, l'unique compte correspondant au filtre s'il n'y en a qu'un.
resolve_account() {
  [ -f "$DOTFILES_ACCOUNTS_TSV" ] || return 1
  local cwd; cwd="$(pwd -P 2>/dev/null || pwd)"
  awk -F'\t' -v t="$1" -v h="$2" -v cwd="$cwd" '
    (t == "" || $2 == t) && (h == "" || $3 == h) && ($2 == "github" || $2 == "gitlab") {
      n++; last = $0
      d = $5
      if (cwd == d || index(cwd, d "/") == 1) {
        if (length(d) > bestlen) { best = $0; bestlen = length(d) }
      }
    }
    END {
      if (best != "") { print best; exit 0 }
      if (n == 1) { print last; exit 0 }
      exit 1
    }
  ' "$DOTFILES_ACCOUNTS_TSV"
}

# ── Qui appelle ? Un compte « agent » à droits réduits (#179) ────────────────
# caller_agent → nom de l'agent IA qui a lancé la commande ; vide pour un humain.
# Claude Code pose CLAUDECODE=1 dans les commandes qu'il lance. opencode n'a pas de marqueur
# documenté : sa fonction opencode() (dotfiles-generate) exporte DOTFILES_AGENT=opencode.
# Un autre outil peut poser DOTFILES_AGENT avec un nom en minuscules, chiffres et tirets.
# Un marqueur d'environnement est un confort, pas une barrière : l'agent peut le retirer
# (env -u CLAUDECODE). Seul « secret set <compte> --confirm » protège le jeton principal.
caller_agent() {
  case "${DOTFILES_AGENT:-}" in
    ''|*[!a-z0-9-]*) ;;
    *) printf '%s\n' "$DOTFILES_AGENT"; return 0 ;;
  esac
  # Marqueurs que les outils posent eux-mêmes sur les commandes de leur agent (#180,
  # docs/recherche/agents-ia.md). Un agent peut les retirer : c'est un signal, pas une frontière.
  if [ "${CLAUDECODE:-}" = 1 ]; then printf 'claude\n'
  elif [ "${GEMINI_CLI:-}" = 1 ]; then printf 'gemini\n'
  elif [ "${CURSOR_AGENT:-}" = 1 ]; then printf 'cursor\n'
  elif [ -n "${CODEX_THREAD_ID:-}" ]; then printf 'codex\n'
  elif [ -n "${COPILOT_AGENT_SESSION_ID:-}" ]; then printf 'copilot\n'; fi
  return 0
}

# Jeton des agents rattaché à son compte (ADR 0016) : secret « <compte>--agent », champ agent = "on"
AGENT_SUFFIX="--agent"
secret_base() { case "$1" in *"$AGENT_SUFFIX") printf '%s\n' "${1%"$AGENT_SUFFIX"}" ;; *) printf '%s\n' "$1" ;; esac; }
account_has_agent() { [ "$(account_key "$1" agent)" = on ]; }
# account_key NOM CLÉ → valeur d'une clé du compte (texte brut, guillemets retirés)
account_key() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  awk -v want="$1" -v key="$2" -v q="'" '
    function val(s,   c, i) {
      sub(/^[^=]*=[ \t]*/, "", s)
      c = substr(s, 1, 1)
      if (c == "\"" || c == q) { s = substr(s, 2); i = index(s, c); if (i) s = substr(s, 1, i - 1) }
      else { sub(/[ \t]*(#.*)?$/, "", s) }
      return s
    }
    function flush() { if (inacc && nm == want && v != "") print v; nm = ""; v = ""; inacc = 0 }
    /^[ \t]*\[/ { flush(); if ($0 ~ /^[ \t]*\[\[[ \t]*data\.accounts[ \t]*\]\]/) inacc = 1; next }
    inacc && /^[ \t]*name[ \t]*=/ { nm = val($0) }
    inacc && $0 ~ "^[ \t]*" key "[ \t]*=" { v = val($0) }
    END { flush() }
  ' "$CHEZMOI_CONFIG" | head -1
}
# account_agent_account NOM → ancien compte « agent » (champ agent_account, avant l'ADR 0016 : à migrer)
account_agent_account() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  awk -v want="$1" -v q="'" '
    function val(s,   c, i) {
      sub(/^[^=]*=[ \t]*/, "", s)
      c = substr(s, 1, 1)
      if (c == "\"" || c == q) { s = substr(s, 2); i = index(s, c); if (i) s = substr(s, 1, i - 1) }
      else { sub(/[ \t]*(#.*)?$/, "", s) }
      return s
    }
    function flush() { if (inacc && nm == want && ag != "") print ag; nm = ""; ag = ""; inacc = 0 }
    /^[ \t]*\[/ { flush(); if ($0 ~ /^[ \t]*\[\[[ \t]*data\.accounts[ \t]*\]\]/) inacc = 1; next }
    inacc && /^[ \t]*name[ \t]*=/ { nm = val($0) }
    inacc && /^[ \t]*agent_account[ \t]*=/ { ag = val($0) }
    END { flush() }
  ' "$CHEZMOI_CONFIG" | head -1
}

# agent_account_ok COMPTE AGENT — le compte agent existe, n'est pas le compte lui-même,
# et a le même type (github ou gitlab) et le même hôte
agent_account_ok() {
  local n="$1" a="$2" t h ah
  valid_name "$a" && [ "$a" != "$n" ] || return 1
  t="$(account_field "$n" 2)"
  case "$t" in github|gitlab) ;; *) return 1 ;; esac
  [ "$(account_field "$a" 2)" = "$t" ] || return 1
  h="$(account_field "$n" 3)"; ah="$(account_field "$a" 3)"
  if [ "$t" = github ]; then [ -n "$h" ] || h=github.com; [ -n "$ah" ] || ah=github.com; fi
  [ "$h" = "$ah" ]
}

# swap_for_agent LIGNE — LIGNE : sortie de resolve_account (nom, type, hôte, login, dossier)
# Humain, ou compte sans agent_account : la ligne telle quelle.
# Agent IA avec agent_account : la même ligne, avec le compte agent (son nom et son login).
# Compte agent déclaré mais inutilisable : message, code 2. Jamais de repli sur le compte principal.
swap_for_agent() {
  local line="$1" name agent
  [ -n "$(caller_agent)" ] || { printf '%s\n' "$line"; return 0; }
  name="$(printf '%s' "$line" | cut -f1)"
  # Jeton des agents du compte (ADR 0016) : même compte, même dossier, autre secret ; absent → aucun jeton
  if account_has_agent "$name"; then
    printf '%s%s\t%s\n' "$name" "$AGENT_SUFFIX" "$(printf '%s' "$line" | cut -f2-)"; return 0
  fi
  agent="$(account_agent_account "$name")"
  [ -n "$agent" ] || { printf '%s\n' "$line"; return 0; }
  if ! agent_account_ok "$name" "$agent"; then
    echo "✗ Compte agent « $agent » inutilisable pour « $name » (il doit exister, avec le même type et le même hôte) : dotfiles set account $name agent_account <compte>" >&2
    return 2
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$agent" "$(printf '%s' "$line" | cut -f2)" "$(printf '%s' "$line" | cut -f3)" "$(account_field "$agent" 4)" "$(printf '%s' "$line" | cut -f5)"
}

# ── gh et glab : des programmes, pas des fonctions zsh (#179) ────────────────
# Les fonctions n'existent que dans un zsh interactif ; l'outil bash d'un agent (opencode, Cursor…)
# lance un shell qui ne lit pas ~/.zshrc. Un programme dans ~/.local/bin, lui, est trouvé partout.

# forge_real OUTIL — le vrai gh ou glab : le premier du PATH qui n'est pas l'enveloppe de dotfiles
forge_real() {
  local tool="$1" shim d dirs
  shim="$(cd "$HOME/.local/bin" 2>/dev/null && pwd -P)/$tool"
  IFS=: read -ra dirs <<<"$PATH"
  for d in ${dirs[@]+"${dirs[@]}"}; do
    [ -n "$d" ] && [ -f "$d/$tool" ] && [ -x "$d/$tool" ] || continue
    [ "$(cd "$d" 2>/dev/null && pwd -P)/$tool" = "$shim" ] && continue
    printf '%s\n' "$d/$tool"; return 0
  done
  return 1
}

# forge_shim OUTIL ARGS… — enveloppe de gh (github) et glab (gitlab) : le jeton du compte du dossier
# courant (celui de son compte agent si la commande vient d'un agent IA) est passé à la seule
# commande lancée, jamais exporté dans le shell. Sans compte reconnu, la commande passe telle quelle.
forge_shim() {
  local tool="$1" type m name host tok real a show=0 agent iso rc prev=""; shift
  case "$tool" in gh) type=github ;; glab) type=gitlab ;; *) die "forge_shim : outil inconnu « $tool »" ;; esac
  real="$(forge_real "$tool")" || die "$tool introuvable dans le PATH (brew install $tool)"
  # Un agent ne fait pas afficher le jeton : « auth » ne lui laisse que « status » sans le jeton
  agent="$(caller_agent)"
  # Un agent n'utilise ni alias ni extension : un alias shell (gh alias set --shell) ou une
  # extension hérite du jeton passé par l'environnement et pourrait l'afficher.
  if [ -n "$agent" ]; then
    case "${1:-}" in
      alias|extension|extensions|ext)
        echo "✗ $tool ${1} : refusé quand la commande vient d'un agent IA (un alias ou une extension verrait le jeton). Lance-la toi-même dans un terminal." >&2
        return 1 ;;
    esac
  fi
  if [ -n "$agent" ] && [ "${1:-}" = auth ]; then
    if [ "${2:-}" = status ]; then
      for a in "${@:3}"; do case "$a" in -t*|--show-token*) show=1 ;; esac; done
    else show=1; fi
    if [ "$show" = 1 ]; then
      echo "✗ $tool auth ${2:-} : refusé quand la commande vient d'un agent IA (le jeton resterait dans sa conversation). Lance-la toi-même dans un terminal." >&2
      return 1
    fi
  fi
  m="$(resolve_account "$type" "")" || m=""
  [ -n "$m" ] || exec "$real" "$@"
  m="$(swap_for_agent "$m")" || return 1   # compte agent inutilisable : message déjà affiché, jamais de repli
  name="$(printf '%s' "$m" | cut -f1)"; host="$(printf '%s' "$m" | cut -f3)"
  tok="$(kc_get "$name")" || die "Jeton « $name » illisible (trousseau verrouillé ? → secret unlock)"
  access_log "$name" "$tool ${1:-}"
  case "$tool" in
    gh)
      if [ "$host" = github.com ]; then export GH_TOKEN="$tok"; else export GH_ENTERPRISE_TOKEN="$tok"; fi
      export GH_HOST="$host" ;;
    glab) export GITLAB_TOKEN="$tok" GITLAB_HOST="https://$host" ;;
  esac
  [ -n "$agent" ] || exec "$real" "$@"
  # Agent : le jeton ne part que vers l'hôte du compte, et sans les alias ni les extensions
  # de l'utilisateur (dossiers de config vides, jetés après la commande).
  for a in "$@"; do
    case "$prev" in --hostname) [ "$a" = "$host" ] || { echo "✗ $tool --hostname $a : refusé quand la commande vient d'un agent IA (le jeton est celui de $host)." >&2; return 1; } ;; esac
    case "$a" in --hostname=*) [ "${a#--hostname=}" = "$host" ] || { echo "✗ $tool $a : refusé quand la commande vient d'un agent IA (le jeton est celui de $host)." >&2; return 1; } ;; esac
    prev="$a"
  done
  iso="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-$tool.XXXXXX")" || die "Dossier temporaire impossible"
  case "$tool" in
    gh)   export GH_CONFIG_DIR="$iso/config" XDG_DATA_HOME="$iso/data" ;;
    glab) export GLAB_CONFIG_DIR="$iso/config" ;;
  esac
  "$real" "$@"; rc=$?
  rm -rf "$iso"
  return $rc
}

# local_hookspaths — dépôts de ~/workspace où gitleaks ne tourne pas au commit : leur core.hooksPath local
# masque les hooks de dotfiles, sauf husky 9 avec le relais de dotfiles (ADR 0017, hooks_scan dans cmd/hooks.sh).
# Sortie : dossier<TAB>hooksPath
local_hookspaths() {
  hooks_scan | awk -F'\t' '$2 == "masque" || $2 == "sans-pre-commit" { print $1 "\t" $3 }'
}

# Registre de conteneurs (ghcr) selon le dossier courant : resolve_registry HÔTE
# Sortie : name<TAB>type<TAB>host<TAB>login<TAB>dir (dir vide = valable partout)
# Règle : le compte lié au dossier le plus spécifique qui contient le dossier courant ;
# sinon le compte valable partout ; sinon l'unique compte de cet hôte.
resolve_registry() {
  [ -f "$DOTFILES_ACCOUNTS_TSV" ] || return 1
  local cwd; cwd="$(pwd -P 2>/dev/null || pwd)"
  awk -F'\t' -v h="$1" -v cwd="$cwd" '
    $2 == "ghcr" && $3 == h {
      n++; last = $0
      if ($5 == "") { anywhere = $0; na++ }
      else if (cwd == $5 || index(cwd, $5 "/") == 1) { if (length($5) > bestlen) { best = $0; bestlen = length($5) } }
    }
    END {
      if (best != "") { print best; exit 0 }
      if (na == 1) { print anywhere; exit 0 }
      if (n == 1) { print last; exit 0 }
      exit 1
    }' "$DOTFILES_ACCOUNTS_TSV"
}

# Jetons de service à fournir à une commande, selon le dossier courant :
# service_env COMMANDE → lignes « VARIABLE<TAB>compte ». Pour chaque variable, le compte
# lié au dossier le plus spécifique, sinon celui valable partout. Jamais d'autre repli :
# hors des dossiers prévus, la variable n'est pas fournie.
# accounts.tsv, pour un service : name service VARIABLE commandes(,) dossier
service_env() {
  [ -f "$DOTFILES_ACCOUNTS_TSV" ] || return 0
  local cwd; cwd="$(pwd -P 2>/dev/null || pwd)"
  awk -F'\t' -v cmd="$1" -v cwd="$cwd" '
    $2 == "service" && index("," $4 ",", "," cmd ",") {
      v = $3
      if ($5 == "") { if (!(v in any)) any[v] = $1 }
      else if ((cwd == $5 || index(cwd, $5 "/") == 1) && length($5) > blen[v]) { best[v] = $1; blen[v] = length($5) }
      seen[v] = 1
    }
    END { for (v in seen) { n = (v in best) ? best[v] : any[v]; if (n != "") print v "\t" n } }' "$DOTFILES_ACCOUNTS_TSV" | sort
}
valid_envvar() {
  case "$1" in PATH|HOME|SHELL|USER|LOGNAME|IFS|PWD|OLDPWD|TERM|TMPDIR|LANG|LC_*|ZDOTDIR|DYLD_*|LD_*|GIT_*|SSH_*) return 1 ;; esac
  printf '%s' "$1" | grep -Eq '^[A-Z_][A-Z0-9_]{0,63}$'
}
# Commandes que dotfiles enveloppe déjà, ou qu'il ne faut pas envelopper
reserved_cmd() { case "$1" in git|gh|glab|claude|opencode|secret|dotfiles|security|sudo|ssh|env|command|builtin) return 0 ;; *) return 1 ;; esac; }
valid_cmds() {
  local c IFS=,
  [ -n "$1" ] || return 1
  for c in $1; do
    printf '%s' "$c" | grep -Eq '^[a-z0-9][a-z0-9._-]{0,40}$' || return 1
    reserved_cmd "$c" && return 1
  done
  return 0
}

# toml_set_key account|tools|runtimes NOM CHAMP VALEUR — remplace ou ajoute
# « CHAMP = "VALEUR" » dans le bloc ; une valeur vide supprime le champ.
toml_set_key() {
  local kind="$1" key="$2" field="$3" value="$4" tmp
  cp "$CHEZMOI_CONFIG" "$CHEZMOI_CONFIG.bak"
  tmp="$(mktemp "${CHEZMOI_CONFIG}.XXXXXX")"
  awk -v kind="$kind" -v key="$key" -v field="$field" -v value="$value" -v q="'" '
    function flush(   i, done, last) {
      if (n == 0) return
      if (hit) {
        done = 0
        for (i = 1; i <= n; i++) if (lines[i] ~ "^[ \t]*" field "[ \t]*=") {
          if (value == "") lines[i] = "\001"; else lines[i] = field " = \"" value "\""
          done = 1
        }
        if (!done && value != "") {
          last = n; while (last > 1 && lines[last] ~ /^[ \t]*$/) last--
          for (i = n; i > last; i--) lines[i + 1] = lines[i]
          lines[last + 1] = field " = \"" value "\""; n++
        }
        hits++
      }
      for (i = 1; i <= n; i++) if (lines[i] != "\001") print lines[i]
      n = 0; hit = 0
    }
    /^[ \t]*\[/ {
      flush()
      inacc = ($0 ~ /^[ \t]*\[\[[ \t]*data\.accounts[ \t]*\]\]/)
      if (kind != "account") {
        t = $0
        if (sub("^[ \t]*\\[[ \t]*data\\." kind "\\.", "", t)) { sub(/[ \t]*\].*$/, "", t); if (t == key) hit = 1 }
      }
    }
    kind == "account" && inacc && /^[ \t]*name[ \t]*=/ {
      v = $0; sub(/^[^=]*=[ \t]*/, "", v); c = substr(v, 1, 1)
      if (c == "\"" || c == q) { v = substr(v, 2); i = index(v, c); if (i) v = substr(v, 1, i - 1) }
      if (v == key) hit = 1
    }
    { lines[++n] = $0 }
    END { flush(); exit (hits == 1 ? 0 : 3) }
  ' "$CHEZMOI_CONFIG" > "$tmp" && mv "$tmp" "$CHEZMOI_CONFIG" || { rm -f "$tmp"; return 1; }
}

# Modèles exposés par une passerelle LiteLLM (un par ligne). La clé passe par
# stdin (curl -H @-) : elle n'apparaît pas dans la liste des processus.
fetch_models() {
  local url; url="$(account_field "$1" 8)"
  [ -n "$url" ] && valid_url "$url" || return 1   # jamais de clé vers une adresse refusée (http…)
  kc_get "$1" | awk '{ print "Authorization: Bearer " $0 }' \
    | curl -fsS --max-time 10 -H @- "$url/v1/models" 2>/dev/null \
    | jq -r '.data[]?.id // empty' 2>/dev/null
}

# Passerelle LiteLLM : les modèles (models) et le modèle par défaut (model) vivent sur
# le compte, pas sur l'outil. Reprend les valeurs encore portées par les outils ;
# ce qui est déjà sur le compte l'emporte. Sans effet une fois la migration faite.
toml_migrate_gateway_data() {
  [ -f "$CHEZMOI_CONFIG" ] || return 0
  local rows tool account t_model t_models f v cur changed=0
  rows="$(toml_tools)"
  [ -n "$rows" ] || return 0
  while IFS="$(printf '\037')" read -r tool _ account t_model _ t_models _ _ _; do
    [ -n "$tool" ] && [ -n "$account" ] && [ -n "$t_model$t_models" ] || continue
    [ "$(account_field "$account" 2)" = litellm ] || continue
    for f in models model; do
      if [ "$f" = models ]; then v="$t_models"; cur="$(account_field "$account" 13)"
      else v="$t_model"; cur="$(account_field "$account" 14)"; fi
      [ -n "$v" ] || continue
      if [ -z "$cur" ]; then toml_set_key account "$account" "$f" "$v" || return 1
      elif [ "$v" != "$cur" ]; then warn "$tool : $f « $v » abandonné, le compte $account garde « $cur »"; fi
      toml_set_key tools "$tool" "$f" "" || return 1
      changed=1
    done
  done <<EOF
$(printf '%s\n' "$rows" | tr '\t' '\037')
EOF
  [ "$changed" = 0 ] || ok "Modèles LiteLLM reportés de l'outil vers le compte"
  return 0
}

# Lance `chezmoi apply` (surchargeable pour les tests)
dotfiles_apply() {
  toml_migrate_gateway_data || warn "Modèles LiteLLM non reportés sur le compte : à faire à la main (dotfiles set account <compte> models …)"
  if [ -n "${DOTFILES_APPLY_CMD:-}" ]; then $DOTFILES_APPLY_CMD
  else
    # Jamais de question de chezmoi : l'aperçu a déjà été validé. Entrée fermée en plus de --force : même une
    # question que --force n'écarte pas échoue tout de suite (la sortie est cachée par bien des appelants :
    # une question posée là attendrait pour toujours, sans rien afficher).
    chezmoi apply --force --no-pager --no-tty </dev/null || { apply_failed_hint; return 1; }
  fi
}

# Code et bibliothèque de dotfiles différents du dépôt (modifiés à la main, par un agent, ou changements du dépôt
# pas encore appliqués) : l'assistant d'identifiants git charge common.sh à chaque fetch, hors de tout garde-fou.
# Code 0 = différents ; sans chezmoi, rien n'est signalé.
dotfiles_tampered() {
  command -v chezmoi >/dev/null 2>&1 || return 1
  ! chezmoi verify "$HOME/.local/bin" "$HOME/.local/lib/dotfiles" </dev/null >/dev/null 2>&1
}

# Dit pourquoi chezmoi apply a pu échouer : les fichiers modifiés hors de chezmoi (colonne de gauche de `chezmoi status`)
apply_failed_hint() {
  local changed
  changed="$(chezmoi status </dev/null 2>/dev/null | awk 'substr($0, 1, 1) != " " { print substr($0, 4) }' | head -5)"
  warn "chezmoi apply a échoué : la config n'est pas (entièrement) appliquée"
  if [ -n "$changed" ]; then
    warn "Fichiers modifiés hors de chezmoi : $(printf '%s' "$changed" | tr '\n' ' ')"
    warn "Voir la différence : chezmoi diff <fichier> ; reprendre la version du dépôt : chezmoi apply --force <fichier>"
  fi
}

# ── Confiance dans les commits (dotfiles update, #46) ─────────────────────────
# Le dépôt exécute du code sur le Mac : avant d'avancer sur origin/main, chaque
# nouveau commit doit être signé par une clé de confiance. Ces clés sont figées
# sur ce Mac dans ~/.config/dotfiles/trust/ ; un commit du dépôt ne peut pas les
# changer. Deux sources :
#   allowed_signers  tes clés de signature SSH (reprises de ~/.config/git/allowed_signers)
#   github.gpg       la clé avec laquelle GitHub signe les fusions de pull request ;
#                    son empreinte est épinglée ici, la clé est téléchargée une fois.
DOTFILES_GITHUB_FPR="${DOTFILES_TRUST_GITHUB_FPR:-968479A1AFF927E37D1A566BB5690EEEBB952194}"
trust_dir() { printf '%s' "${DOTFILES_TRUST_DIR:-$DOTFILES_CONFIG_DIR/trust}"; }

# Importe une clé publique dans un trousseau gpg jetable et dit si l'empreinte épinglée y figure
trust_gpg_has_pinned() {   # trust_gpg_has_pinned TROUSSEAU
  GNUPGHOME="$1" gpg --batch --with-colons --fingerprint 2>/dev/null \
    | awk -F: -v want="$DOTFILES_GITHUB_FPR" '$1 == "fpr" && toupper($10) == toupper(want) { f = 1 } END { exit f ? 0 : 1 }'
}

# trust_init [--force] : fige les clés de confiance (une seule fois, sauf --force)
trust_init() {
  local force=0 d gh tmp keysrc
  [ "${1:-}" = --force ] && force=1
  d="$(trust_dir)"
  if [ -d "$d" ] && [ $force = 0 ]; then return 0; fi
  mkdir -p "$d" && chmod 700 "$d" || return 1
  # Clés SSH : celles de ce Mac (comptes git), sinon un fichier vide à compléter
  keysrc="${DOTFILES_TRUST_SIGNERS:-$HOME/.config/git/allowed_signers}"
  if [ -f "$keysrc" ]; then cp "$keysrc" "$d/allowed_signers"; else : > "$d/allowed_signers"; fi
  # Clé GitHub (fusions de pull request) : exige gpg ; l'empreinte doit être celle qui est épinglée
  if command -v gpg >/dev/null 2>&1; then
    tmp="$(mktemp -d)" && chmod 700 "$tmp" || return 1
    gh="$tmp/github.gpg"
    if [ -n "${DOTFILES_TRUST_GITHUB_KEY:-}" ]; then cp "$DOTFILES_TRUST_GITHUB_KEY" "$gh" 2>/dev/null
    else curl -fsSL --max-time 20 "https://github.com/web-flow.gpg" -o "$gh" 2>/dev/null; fi
    if [ -s "$gh" ] && GNUPGHOME="$tmp" gpg --batch --quiet --import "$gh" >/dev/null 2>&1 && trust_gpg_has_pinned "$tmp"; then
      cp "$gh" "$d/github.gpg"
    else
      warn "Clé de signature de GitHub non récupérée (réseau, ou empreinte différente de celle attendue) : les fusions faites sur GitHub seront refusées. Relance : dotfiles trust init --force"
      rm -f "$d/github.gpg"
    fi
    rm -rf "$tmp"
  else
    warn "gpg est absent : les fusions faites sur GitHub ne peuvent pas être vérifiées (brew install gnupg, puis dotfiles trust init --force)"
  fi
  return 0
}

# trust_check DE A : vérifie la signature de chaque commit de DE..A. Affiche les refus sur stderr.
# pr_proof SHA — une pull request fusionnée dans la branche suivie porte ce commit (API de GitHub).
# 0 = prouvé ; sinon la raison sur stdout. Sans réponse de l'API : refus (on ne sait pas, donc non).
# Dépôt : DOTFILES_UPDATE_REPO (propriétaire/dépôt), sinon l'adresse d'origin sur github.com.
pr_proof() {
  local sha="$1" repo url tok resp
  repo="${DOTFILES_UPDATE_REPO:-}"
  if [ -z "$repo" ]; then
    url="$(git remote get-url origin 2>/dev/null)"
    case "$url" in *github.com[:/]*) repo="${url#*github.com[:/]}"; repo="${repo%.git}" ;; esac
  fi
  case "$repo" in */*) ;; *) echo "signé par GitHub, mais dépôt hors de github.com : pas de preuve de pull request possible"; return 1 ;; esac
  # Jeton du dossier (dépôt privé), lu par git comme pour un fetch ; passé par stdin, jamais en argument
  tok="$(printf 'protocol=https\nhost=github.com\n\n' | GIT_TERMINAL_PROMPT=0 git credential fill 2>/dev/null | sed -n 's/^password=//p')"
  resp="$( { printf 'Accept: application/vnd.github+json\n'; [ -z "$tok" ] || printf 'Authorization: Bearer %s\n' "$tok"; } \
    | curl -sf --max-time 10 -H @- "https://api.github.com/repos/$repo/commits/$sha/pulls" 2>/dev/null)" \
    || { if [ -z "$tok" ]; then echo "signé par GitHub, mais l'API de GitHub n'a pas répondu, et git n'a aucun jeton github.com pour ce dépôt (privé ?) : impossible de prouver une pull request (git -C $(pwd) fetch doit marcher sans invite)"
         else echo "signé par GitHub, mais l'API de GitHub n'a pas répondu : impossible de prouver une pull request (réessaie, ou --no-verify après relecture)"; fi; return 1; }
  printf '%s' "$resp" | jq -e --arg b "${DOTFILES_BRANCH:-main}" 'type == "array" and any(.[]; .merged_at != null and .base.ref == $b)' >/dev/null 2>&1 && return 0
  echo "signé par GitHub, mais aucune pull request fusionnée ne le porte (modification directe sur $DOTFILES_BRANCH ?)"
  return 1
}
trust_check() {
  local from="$1" to="$2" d sha bad=0 gnupg="" out why
  d="$(trust_dir)"
  [ -d "$d" ] || { warn "Aucune clé de confiance figée ($d) : dotfiles trust init"; return 1; }
  if [ -s "$d/github.gpg" ] && command -v gpg >/dev/null 2>&1; then
    gnupg="$(mktemp -d)" && chmod 700 "$gnupg" && GNUPGHOME="$gnupg" gpg --batch --quiet --import "$d/github.gpg" >/dev/null 2>&1 || true
  fi
  for sha in $(git rev-list --reverse "$from..$to" 2>/dev/null); do
    out="$(GNUPGHOME="${gnupg:-/nonexistent}" git -c gpg.ssh.allowedSignersFile="$d/allowed_signers" -c gpg.ssh.program=ssh-keygen -c gpg.program=gpg verify-commit --raw "$sha" 2>&1)"
    if [ $? = 0 ]; then
      # Signature GPG : elle doit venir de la clé épinglée (le trousseau jetable n'en contient pas d'autre)
      if printf '%s\n' "$out" | grep -q '^\[GNUPG:\] VALIDSIG'; then
        if printf '%s\n' "$out" | grep '^\[GNUPG:\] VALIDSIG' | grep -qi "$DOTFILES_GITHUB_FPR"; then
          # La clé de GitHub signe aussi une modification faite dans l'interface web directement sur main,
          # ou par l'API : il faut en plus une pull request fusionnée qui porte ce commit (#189, ADR 0015)
          why="$(pr_proof "$sha")" && continue
        else why="signature GPG d'une autre clé que GitHub"; fi
      else continue; fi
    else
      why="$(git cat-file commit "$sha" | grep -q 'BEGIN SSH SIGNATURE' && echo "clé SSH inconnue ou signature invalide" \
        || { git cat-file commit "$sha" | grep -q 'BEGIN PGP SIGNATURE' && echo "signature GPG non reconnue (clé de GitHub absente ou autre)" || echo "commit non signé"; })"
    fi
    bad=$((bad + 1))
    warn "  ✗ $(git log -1 --format='%h %s' "$sha") — $why"
  done
  [ -z "$gnupg" ] || rm -rf "$gnupg"
  [ $bad = 0 ]
}

# Secrets connus : enregistrés par secret set, comptes, clés de signature, serveurs MCP
known_secrets() {
  { [ -f "$DOTFILES_EXPIRY_FILE" ] && cut -f1 "$DOTFILES_EXPIRY_FILE"
    toml_accounts | cut -f1
    toml_accounts | awk -F'\t' '$12 == "on" { print "sign-" $1 }'
    toml_mcp | cut -f4 | tr ',' '\n'
  } | grep -v / | grep . | sort -u
}
