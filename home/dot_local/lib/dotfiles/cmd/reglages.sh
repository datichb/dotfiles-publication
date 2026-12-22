# shellcheck shell=bash
# dotfiles : dotfiles set, réglages macOS déclarés (dotfiles pref).
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── Réglages ─────────────────────────────────────────────────────────────────
# Revue de fin de session (ADR 0003 § 6) : outil, compte et modèle, propres à ce Mac (non versionnés)
cmd_set_brain() {
  local field="${1:-}" value="${2-}" t
  brain_enabled || die "Réglages du module brain : dotfiles module add brain d'abord"
  [ $# -ge 2 ] || die "Usage : dotfiles set brain runner claude-code|opencode · set brain account <compte LiteLLM ou Bedrock> · set brain model <modèle> · set brain owner <prénom>"
  case "$field" in
    runner)  case "$value" in claude-code|opencode|"") ;; *) die "runner : claude-code ou opencode" ;; esac
             data_set brain_runner "$(toml_quote "$value")" ;;
    account) if [ -n "$value" ]; then
               account_exists "$value" || die "Compte inconnu : $value"
               t="$(account_field "$value" 2)"
               case "$t" in litellm|bedrock) ;; *) die "$value est un compte $t : la revue demande un compte LiteLLM ou Bedrock" ;; esac
             fi
             data_set brain_review_account "$(toml_quote "$value")" ;;
    model)   valid_model "$value" || die "Modèle invalide : $value"
             data_set brain_model "$(toml_quote "$value")" ;;
    owner)   case "$value" in *[0-9\"\\\$\`\<\>\{\}\[\]\(\)\;\&\|\*\?\!\#/=:@]*) die "Prénom invalide : lettres, espaces, apostrophe ou tiret" ;; esac
             [ ${#value} -le 40 ] || die "Prénom trop long (40 caractères au plus)"
             data_set brain_owner "$(toml_quote "$value")" ;;
    machines) case "$value" in on) [ -n "$(data_get brain_remote)" ] || die "Suivre ses autres Macs demande un dépôt de contexte distant (dotfiles brain remote <adresse>)"
                                    data_set brain_machines true ;;
                                off) data_set brain_machines false ;; *) die "machines : on ou off" ;; esac ;;
    *) die "Champ « $field » inconnu (runner, account, model, owner, machines)" ;;
  esac
  ok "brain $field = ${value:-(retiré)}"
}

cmd_set() {
  local kind="${1:-}" name="${2:-}" field="${3:-}" value="${4-}" type acct
  if [ "$kind" = brain ]; then cmd_set_brain "${2:-}" "${3-}"; return; fi
  if [ "$kind" = cockpit ]; then cmd_set_cockpit "${2:-}" "${3-}"; return; fi
  if [ "$kind" = export ]; then
    [ "${2:-}" = dossier ] && [ $# -ge 3 ] || die "Usage : dotfiles set export dossier <chemin> (\"\" = dossier courant)"
    [ -z "${3}" ] || valid_text "$3" || die "Chemin invalide : $3"
    data_set export_dir "$(toml_quote "$3")" || die "Réglage impossible"; ok "Exports dans : ${3:-le dossier courant}"; return
  fi
  [ $# -ge 4 ] || die "Usage : dotfiles set account <nom> <champ> <valeur> | dotfiles set tool <outil> <champ> <valeur> | dotfiles set casquette <nom> passerelle <compte>"
  case "$kind" in
    casquette)
      brain_enabled || die "Les casquettes demandent le module brain (dotfiles module add brain)"
      case "$field" in
        passerelle) brain_casq_run casquette passerelle "$name" "$value" ;;
        symbole|couleur) brain_casq_run casquette identite "$name" "$field" "$value" && invite_casquettes_write ;;
        usage) brain_casq_run casquette usage "$name" "$value" ;;
        *) die "Champ « $field » inconnu pour une casquette (passerelle, symbole, couleur, usage)" ;;
      esac; return ;;
    account)
      if [ "$field" = casquette ]; then
        brain_enabled || die "Les casquettes demandent le module brain (dotfiles module add brain)"
        # Un compte retiré de ce Mac peut encore être rendu à commun (nettoyage du fichier)
        account_exists "$name" || [ -z "$value" ] || die "Compte inconnu : $name"
        brain_casq_run casquette assign "$name" "$value" || exit 1
        invite_casquettes_write; casquette_hint_move "$name"; return
      fi
      account_exists "$name" || die "Compte inconnu : $name"
      type="$(account_field "$name" 2)"
      case "$type:$field" in
        litellm:url)     value="$(normalize_url "$value")"; valid_url "$value" || die "Adresse refusée ($value) : $(url_problem "$value")" ;;
        litellm:model)   valid_model "$value" || die "Modèle invalide : $value" ;;
        litellm:models)  value="$(normalize_models "$value")"; [ -z "$value" ] || valid_models "$value" || die "Liste invalide : $value" ;;
        litellm:context) case "$value" in ''|*[!0-9]*) [ -z "$value" ] || die "Contexte invalide : un nombre de tokens (ex. 32768), vide pour retirer" ;; esac ;;
        bedrock:region)  valid_region "$value" || die "Région invalide : $value" ;;
        github:email|gitlab:email)       valid_email "$value" || die "Email refusé (« $value ») : $(email_problem "$value")" ;;
        github:login|gitlab:login)       valid_token "$value" || die "Login invalide (pas d'espace ni de guillemet)" ;;
        github:host|gitlab:host)         valid_host "$value" || die "Hôte invalide (sans https:// ni /) : $value" ;;
        github:fullname|gitlab:fullname) valid_text "$value" || die "Nom invalide" ;;
        github:agent_account|gitlab:agent_account|github:agent|gitlab:agent)
          die "Le jeton des agents se pose avec : dotfiles account agent $name (il reste rattaché au compte, sans second compte)" ;;
        *) die "Champ « $field » non modifiable pour un compte $type" ;;
      esac
      toml_set_key account "$name" "$field" "$value" || die "Modification impossible" ;;
    tool)
      name="$(tool_key "$name")" || die "Outil inconnu : ${2:-}"
      toml_tools | awk -F'\t' -v k="$name" '$1 == k { f = 1 } END { exit !f }' || die "${2} n'est pas configuré"
      acct="$(toml_tools | awk -F'\t' -v k="$name" '$1 == k { print $3 }')"
      # Sur une passerelle LiteLLM, model et models appartiennent au compte
      if { [ "$field" = model ] || [ "$field" = models ]; } && [ "$(account_field "$acct" 2)" = litellm ]; then
        info "  $field est porté par le compte LiteLLM $acct"
        if [ "$field" = model ]; then valid_model "$value" || die "Modèle invalide : $value"
        else value="$(normalize_models "$value")"; [ -z "$value" ] || valid_models "$value" || die "Liste invalide : $value"; fi
        toml_set_key account "$acct" "$field" "$value" || die "Modification impossible"
        ok "account $acct : $field = ${value:-(retiré)}"; dotfiles_apply; return
      fi
      case "$field" in
        model)  valid_model "$value" || die "Modèle invalide : $value" ;;
        models) value="$(normalize_models "$value")"; [ -z "$value" ] || valid_models "$value" || die "Liste invalide : $value" ;;
        region) [ -z "$value" ] || valid_region "$value" || die "Région invalide : $value" ;;
        profile)
          [ -z "$value" ] || { valid_name "$value" && [ -f "$DOTFILES_CONFIG_DIR/profiles/${name//_/-}/$value.json" ]; } \
            || die "Profil inconnu : $value (voir ~/.config/dotfiles/profiles/${name//_/-}/)" ;;
        cache)
          [ "$name" = opencode ] || die "Champ « $field » réservé à opencode"
          case "$value" in ''|on) ;; *) die "cache : « on » pour activer, \"\" pour désactiver" ;; esac ;;
        small_model|input_limit)
          [ "$name" = opencode ] || die "Champ « $field » réservé à opencode"
          if [ "$field" = small_model ]; then valid_model "$value" || die "Modèle invalide : $value"
          else case "$value" in ''|[1-9][0-9][0-9][0-9]|[1-9][0-9][0-9][0-9][0-9]|[1-9][0-9][0-9][0-9][0-9][0-9]|[1-9][0-9][0-9][0-9][0-9][0-9][0-9]) ;;
            *) die "input_limit : nombre de tokens attendu (ex. 120000)" ;; esac; fi ;;
        *) die "Champ « $field » inconnu (model, models, region, profile, small_model, input_limit ou cache)" ;;
      esac
      toml_set_key tools "$name" "$field" "$value" || die "Modification impossible" ;;
    *) die "Usage : dotfiles set account|tool …" ;;
  esac
  ok "$kind $2 : $field = ${value:-(retiré)}"
  dotfiles_apply
}

# ── Réglages macOS déclarés (#217, ADR 0013) ─────────────────────────────────
cmd_pref() {
  local action="${1:-list}" name="${2:-}" value="${3-}" v cur n=0 d
  ensure_config
  case "$action" in
    list|ls)
      section "Réglages macOS" "$(prefs_declared | grep -c .) déclaré(s) sur $(pref_names | grep -c .)"
      local rows="" decl
      while IFS='|' read -r n _ _ _ _ d; do
        decl="$(prefs_declared | awk -F'\t' -v k="$n" '$1 == k { print $2 }')"; cur="$(pref_read "$n")"
        if [ -z "$decl" ]; then v="·"; elif [ "$cur" = "$(pref_expected "$n" "$decl")" ]; then v="✓"; else v="⚠"; fi
        rows="$rows$v $n	${decl:--}	${cur:-(défaut)}	$d
"
      done <<EOF_CAT
$DOTFILES_PREFS
EOF_CAT
      printf 'RÉGLAGE\tVOULU\tACTUEL\tDESCRIPTION\n%s' "$rows" | table
      info "  ${C_D}✓ conforme · ⚠ diffère (dotfiles clean) · non déclaré : dotfiles pref add <réglage> <valeur>${C_Z}" ;;
    add|set)
      [ -n "$name" ] && [ $# -ge 3 ] || die "Usage : dotfiles pref add <réglage> <valeur> (la liste : dotfiles pref list)"
      pref_known "$name" || die "Réglage inconnu : $name (la liste : dotfiles pref list)"
      v="$(pref_norm "$name" "$value")" || die "Valeur refusée pour $name ($(pref_field "$name" 4)) : $value"
      pref_write "$name" "$v" || die "defaults n'a pas pu écrire $name"
      pref_cfg_set "$name" "$v" || die "Mise à jour de la config impossible"
      ok "$name = $v $(d="$(pref_field "$name" 5)"; [ -z "$d" ] || printf '%s(%s relancé)%s' "$C_D" "$d" "$C_Z")" ;;
    remove|rm)
      [ -n "$name" ] || die "Usage : dotfiles pref remove <réglage>"
      prefs_declared | cut -f1 | grep -qxF -- "$name" || die "$name n'est pas déclaré (dotfiles pref list)"
      pref_cfg_set "$name" || die "Mise à jour de la config impossible"
      ok "$name n'est plus déclaré ; sa valeur actuelle reste sur ce Mac" ;;
    sync)
      while IFS="$(printf '\t')" read -r name value cur; do
        [ -n "$name" ] || continue
        pref_write "$name" "$value" && { ok "$name = $value"; n=$((n + 1)); } || warn "$name : écriture impossible"
      done <<EOF_DRIFT
$(prefs_drift)
EOF_DRIFT
      [ "$n" -gt 0 ] || ok "Réglages macOS conformes" ;;
    *) die "Usage : dotfiles pref list | add <réglage> <valeur> | remove <réglage> | sync" ;;
  esac
}
