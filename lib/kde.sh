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
  warn "Log out and back in (or reboot) so Plasma reloads the restored settings."
}
