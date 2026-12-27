#!/usr/bin/env bash
# KDE Plasma settings capture and restore.

KDE_CONFIG_FILES=(
  kdeglobals
  kwinrc
  kwinrulesrc
  kwinoutputconfig.json
  plasmarc
  plasmashellrc
  plasma-org.kde.plasma.desktop-appletsrc
  plasmanotifyrc
  plasma-localerc
  kscreenlockerrc
  kcminputrc
  kxkbrc
  kglobalshortcutsrc
  khotkeys
  khotkeysrc
  ksmserverrc
  ksplashrc
  krunnerrc
  klipperrc
  dolphinrc
  konsolerc
  katerc
  spectaclerc
  powerdevilrc
  breezerc
  gtkrc
  gtkrc-2.0
  mimeapps.list
  Trolltech.conf
  kded5rc
  kdedefaults
  systemsettingsrc
  baloofilerc
)

KDE_CONFIG_DIRS=(
  gtk-2.0
  gtk-3.0
  gtk-4.0
  Kvantum
  plasma-workspace
  kdedefaults
  autostart
  systemd/user
)

KDE_SHARE_DIRS=(
  plasma
  kwin
  konsole
  kxmlgui5
  kglobalaccel
  aurorae
  color-schemes
  plasma_icons
  sddm
  kscreen
)

backup_kde() {
  log "Saving KDE Plasma settings"
  local dest_cfg="$PROFILE_KDE/config"
  local dest_share="$PROFILE_KDE/share"
  mkdir -p "$dest_cfg" "$dest_share"

  local name
  for name in "${KDE_CONFIG_FILES[@]}"; do
    copy_file "$BOOTSTRAP_HOME/.config/$name" "$dest_cfg/$name"
  done
  for name in "${KDE_CONFIG_DIRS[@]}"; do
    if [[ -d "$BOOTSTRAP_HOME/.config/$name" ]]; then
      copy_tree "$BOOTSTRAP_HOME/.config/$name" "$dest_cfg/$name"
    fi
  done
  for name in "${KDE_SHARE_DIRS[@]}"; do
    if [[ -d "$BOOTSTRAP_HOME/.local/share/$name" ]]; then
      copy_tree "$BOOTSTRAP_HOME/.local/share/$name" "$dest_share/$name"
    fi
  done

  if [[ -f "$BOOTSTRAP_HOME/.config/konsave/conf.yaml" ]]; then
    copy_file "$BOOTSTRAP_HOME/.config/konsave/conf.yaml" "$PROFILE_KDE/konsave-conf.yaml"
  fi

  backup_kglobalaccel_commands
}

# Custom Plasma shortcuts launch commands from ~/.local/share/kglobalaccel.
# Copy any home files those commands run, such as helper scripts.
backup_kglobalaccel_commands() {
  local src="$BOOTSTRAP_HOME/.local/share/kglobalaccel"
  local dest="$PROFILE_KDE/shortcut-commands"
  rm -rf "$dest"
  [[ -d "$src" ]] || return 0

  local desktop exec_line token path rel
  shopt -s nullglob
  for desktop in "$src"/*.desktop; do
    exec_line="$(awk -F= '/^Exec=/{sub(/^Exec=/,""); print; exit}' "$desktop")"
    [[ -n "$exec_line" ]] || continue
    exec_line="${exec_line//\$HOME/$BOOTSTRAP_HOME}"
    exec_line="${exec_line//\~/$BOOTSTRAP_HOME}"
    for token in $exec_line; do
      path="$token"
      [[ "$path" == "$BOOTSTRAP_HOME"/* ]] || continue
      [[ -f "$path" ]] || continue
      rel="${path#"$BOOTSTRAP_HOME"/}"
      copy_file "$path" "$dest/$rel"
    done
  done
  shopt -u nullglob
}

restore_kglobalaccel_commands() {
  local src="$PROFILE_KDE/shortcut-commands"
  [[ -d "$src" ]] || return 0
  log "Restoring files used by custom KDE shortcuts"
  rsync -a "$src"/ "$BOOTSTRAP_HOME"/
}

restore_kde() {
  log "Restoring KDE Plasma settings"
  local src_cfg="$PROFILE_KDE/config"
  local src_share="$PROFILE_KDE/share"
  mkdir -p "$BOOTSTRAP_HOME/.config" "$BOOTSTRAP_HOME/.local/share"

  if [[ -d "$src_cfg" ]]; then
    rsync -a "$src_cfg"/ "$BOOTSTRAP_HOME/.config"/
  fi
  if [[ -d "$src_share" ]]; then
    rsync -a "$src_share"/ "$BOOTSTRAP_HOME/.local/share"/
  fi
  restore_kglobalaccel_commands
  warn "Log out and back in (or reboot) so Plasma reloads the restored settings."
}

set_default_file_manager() {
  need_cmd thunar
  need_cmd xdg-mime
  [[ -f /usr/share/applications/thunar.desktop ]] || die "thunar.desktop is missing"
  log "Setting Thunar as the default file manager"
  mkdir -p "$BOOTSTRAP_HOME/.config"
  xdg-mime default thunar.desktop inode/directory
  xdg-mime default thunar.desktop application/x-wayland-gnome-saved-search || true
  local current
  current="$(xdg-mime query default inode/directory)"
  [[ "$current" == "thunar.desktop" ]] || die "default file manager is $current, expected thunar.desktop"
}
