# Fonctions shell — géré par chezmoi.

# gh / glab : ce sont des programmes (~/.local/bin/gh et glab, enveloppes de dotfiles), pas des
# fonctions : un agent IA lance un shell qui ne lit pas ce fichier, et doit recevoir le jeton de
# son compte agent, ou aucun. Voir forge_shim dans ~/.local/lib/dotfiles/common.sh.

# Alerte d'expiration : lit le registre (sans secret) une fois par jour.
_dotfiles_expiry_check() {
  local f=$HOME/.local/state/dotfiles/expiry.tsv stamp=$ZCACHE/expiry-stamp
  [[ -r $f ]] || return 0
  zmodload -F zsh/datetime b:strftime p:EPOCHSECONDS 2>/dev/null || return 0
  local today soon name exp rest t0 te n
  strftime -s today %Y-%m-%d $EPOCHSECONDS
  strftime -r -s t0 %Y-%m-%d $today 2>/dev/null || t0=$EPOCHSECONDS
  [[ -r $stamp && "$(<$stamp)" == $today ]] && return 0
  strftime -s soon %Y-%m-%d $(( EPOCHSECONDS + 14 * 86400 ))
  local -a msg
  while IFS=$'\t' read -r name exp rest; do
    [[ -z $exp || $exp == none ]] && continue
    # Même format que dotfiles : relatif, avec le jour et le mois
    strftime -r -s te %Y-%m-%d $exp 2>/dev/null || te=$t0
    if (( te >= t0 )); then n=$(( (te - t0 + 43200) / 86400 )); else n=$(( -((t0 - te + 43200) / 86400) )); fi
    if [[ $exp < $today ]]; then (( n = -n )); msg+=("  ✗ $name : expiré depuis $n jour${${n:#1}:+s} (${exp[9,10]}/${exp[6,7]})")
    elif [[ ! $exp > $soon ]]; then
      if (( n == 0 )); then msg+=("  ⚠ $name : expire aujourd’hui (${exp[9,10]}/${exp[6,7]})")
      else msg+=("  ⚠ $name : expire dans $n jour${${n:#1}:+s} (${exp[9,10]}/${exp[6,7]})"); fi
    fi
  done < $f
  print -r -- $today >| $stamp
  (( $#msg )) && print -l -- "🔑 Jetons à renouveler (secret set <nom>) :" $msg
  return 0
}

# dotfiles update recharge le shell (exec zsh) une fois la mise à jour appliquée : la commande laisse
# un drapeau, la fonction fait le exec ici, dans ce shell. Pas de rechargement si des tâches tournent
# encore en arrière-plan (exec les tuerait), ni avec DOTFILES_NO_RELOAD=1.
dotfiles() {
  local flag=${DOTFILES_STATE_DIR:-$HOME/.local/state/dotfiles}/shell-reload rc
  rm -f $flag
  DOTFILES_SHELL_RELOAD=1 command dotfiles "$@"; rc=$?
  if [[ -f $flag ]]; then
    rm -f $flag
    if [[ -o interactive && -z $DOTFILES_NO_RELOAD ]] && (( ${#jobstates} == 0 )); then
      print -P "  %F{8}Rechargement du shell (exec zsh)…%f"; exec zsh
    fi
    print "  Rouvre le Terminal (ou exec zsh) pour charger la nouvelle config."
  fi
  return $rc
}

# Casquette du dossier dans l'invite (#215) : la table vient de generated/casquettes.zsh (module brain).
# Une seule variable DOTFILES_CASQ_<COULEUR> est posée (« ▲ mission-b ») : starship en affiche une par
# couleur, avec le bon style. Calcul en zsh pur à chaque cd, aucun processus.
_dotfiles_casq_chpwd() {
  (( ${+_dotfiles_casq_dirs} )) || return 0
  local d=${PWD:A} k best=""
  for k in ${(k)_dotfiles_casq_dirs}; do
    [[ $d == $k || $d == $k/* ]] && (( ${#k} > ${#best} )) && best=$k
  done
  unset DOTFILES_CASQ_BLEU DOTFILES_CASQ_VIOLET DOTFILES_CASQ_CYAN_VIF DOTFILES_CASQ_LAITON \
    DOTFILES_CASQ_BLEU_VIF DOTFILES_CASQ_VIOLET_VIF DOTFILES_CASQ_CYAN DOTFILES_CASQ_GRIS
  local v=${_dotfiles_casq_dirs[$best]:-$_dotfiles_casq_commun}
  [[ -n $v ]] && export "${v%% *}=${v#* }"
}

# Historique : une commande qui semble contenir un jeton n'est jamais enregistrée.
# Le motif est celui de dotfiles (secret-pattern, partagé avec les outils en bash et Python).
_dotfiles_secret_re='(glpat-|github_pat_|gh[pousr]_|sk-|ABSK)[A-Za-z0-9_.=+/-]{16,}'
# Lu par `read` (intégré à zsh) : aucun processus au démarrage (#193)
[[ -r ${DOTFILES_LIB:-$HOME/.local/lib/dotfiles}/secret-pattern ]] \
  && IFS= read -r _dotfiles_secret_re < ${DOTFILES_LIB:-$HOME/.local/lib/dotfiles}/secret-pattern
zshaddhistory() {
  if [[ $1 =~ $_dotfiles_secret_re ]]; then
    print -u2 -- "⚠ Commande non enregistrée dans l'historique : elle semble contenir un jeton. S'il a fuité, révoque-le."
    return 1
  fi
  return 0
}
