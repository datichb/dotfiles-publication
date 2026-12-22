# shellcheck shell=bash
# dotfiles : barre des menus (SwiftBar).
# Chargé par ~/.local/bin/dotfiles après common.sh (#194) ; chaque fichier définit des fonctions, rien ne s'exécute au chargement.

# ── Barre des menus (SwiftBar) ───────────────────────────────────────────────
MENUBAR_LABEL="io.dotfiles.status"
MENUBAR_PLIST="$HOME/Library/LaunchAgents/$MENUBAR_LABEL.plist"
MENUBAR_PLUGIN="$DOTFILES_CONFIG_DIR/swiftbar/dotfiles.5m.sh"
MENUBAR_LINK_NOTE="$DOTFILES_STATE_DIR/menubar-link"   # lien posé dans le dossier de plugins de l'utilisateur
menubar_enabled() { [ "$(data_get menubar)" = true ]; }

# Demande à SwiftBar de relire l'état (sans voler le focus)
menubar_ping() {
  menubar_enabled || return 0
  command -v open >/dev/null 2>&1 && open -g "swiftbar://refreshplugin?name=dotfiles" >/dev/null 2>&1
  return 0
}

menubar_agent_write() {
  mkdir -p "$(dirname "$MENUBAR_PLIST")" "$DOTFILES_STATE_DIR"
  cat > "$MENUBAR_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$MENUBAR_LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$HOME/.local/bin/dotfiles</string><string>menubar</string><string>refresh</string></array>
  <key>StartInterval</key><integer>3600</integer>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>EnvironmentVariables</key>
  <dict><key>PATH</key><string>$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
  <key>DOTFILES_BACKGROUND</key><string>1</string></dict>
  <key>StandardOutPath</key><string>/dev/null</string>
  <key>StandardErrorPath</key><string>$DOTFILES_STATE_DIR/menubar.log</string>
</dict>
</plist>
PLIST
  launchctl bootout "gui/$(id -u)/$MENUBAR_LABEL" >/dev/null 2>&1
  launchctl bootstrap "gui/$(id -u)" "$MENUBAR_PLIST" 2>/dev/null || warn "Agent de lancement non chargé : il le sera à la prochaine session"
}

cmd_menubar() {
  local dir
  case "${1:-}" in
    on)
      need_brew; ensure_config
      [ -x "$MENUBAR_PLUGIN" ] || dotfiles_apply >/dev/null
      [ -x "$MENUBAR_PLUGIN" ] || die "Plugin introuvable : $MENUBAR_PLUGIN (chezmoi apply)"
      # 1. SwiftBar, déclaré au catalogue
      if ! is_declared cask swiftbar; then
        if is_installed cask swiftbar; then toml_add_app cask swiftbar; ok "SwiftBar ajouté au catalogue"
        else
          step "brew install --cask swiftbar"
          brew install --cask swiftbar >/dev/null 2>&1 || die "Installation de SwiftBar échouée"
          toml_add_app cask swiftbar; ok "SwiftBar installé et ajouté au catalogue"
        fi
      fi
      # 2. Plugin : dans le dossier de plugins de SwiftBar s'il en a un, sinon ce dossier devient le nôtre
      dir="$(defaults read com.ameba.SwiftBar PluginDirectory 2>/dev/null)"
      dir="$(expand_tilde "$dir")"
      if [ -z "$dir" ]; then
        defaults write com.ameba.SwiftBar PluginDirectory "$(dirname "$MENUBAR_PLUGIN")"
        ok "Dossier de plugins de SwiftBar : $(dirname "$MENUBAR_PLUGIN")"
      elif [ "$dir" != "$(dirname "$MENUBAR_PLUGIN")" ]; then
        mkdir -p "$dir" && ln -sf "$MENUBAR_PLUGIN" "$dir/dotfiles.5m.sh" || die "Impossible d'ajouter le plugin dans $dir"
        mkdir -p "$DOTFILES_STATE_DIR"; printf '%s\n' "$dir/dotfiles.5m.sh" > "$MENUBAR_LINK_NOTE"
        ok "Plugin ajouté à tes plugins SwiftBar ($dir)"
      fi
      # 3. Calcul en arrière-plan toutes les heures
      menubar_agent_write; ok "État recalculé toutes les heures (agent $MENUBAR_LABEL)"
      data_set menubar true
      dotfiles_apply >/dev/null
      status_compute >/dev/null 2>&1 || true
      command -v open >/dev/null 2>&1 && open -g -a SwiftBar >/dev/null 2>&1
      menubar_ping
      ok "Barre des menus activée"
      info "    ${C_D}Si SwiftBar demande un dossier de plugins au premier lancement, choisis $(dirname "$MENUBAR_PLUGIN")${C_Z}" ;;
    off)
      ensure_config
      launchctl bootout "gui/$(id -u)/$MENUBAR_LABEL" >/dev/null 2>&1
      rm -f "$MENUBAR_PLIST"
      if [ -f "$MENUBAR_LINK_NOTE" ]; then
        dir="$(cat "$MENUBAR_LINK_NOTE")"
        [ -L "$dir" ] && rm -f "$dir"
        rm -f "$MENUBAR_LINK_NOTE"
      fi
      command -v open >/dev/null 2>&1 && open -g "swiftbar://disableplugin?name=dotfiles" >/dev/null 2>&1
      data_set menubar false
      ok "Barre des menus désactivée (SwiftBar reste installé : dotfiles app remove swiftbar)" ;;
    refresh)
      status_compute >/dev/null 2>&1 || die "Calcul de l'état impossible"
      menubar_ping ;;
    ""|status)
      if menubar_enabled; then
        ok "Activée"
        [ -f "$MENUBAR_PLIST" ] && ok "Agent : $MENUBAR_PLIST" || warn "Agent absent → dotfiles menubar on"
      else info "  Désactivée → dotfiles menubar on"; fi ;;
    *) die "Usage : dotfiles menubar on|off|refresh" ;;
  esac
}
