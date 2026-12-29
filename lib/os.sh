#!/usr/bin/env bash
# OS settings: fstab, sshd, locale, boot, services.

OS_FILES=(
  /etc/fstab
  /etc/hostname
  /etc/hosts
  /etc/locale.conf
  /etc/vconsole.conf
  /etc/pacman.conf
  /etc/ssh/sshd_config
  /etc/ssh/ssh_config
  /etc/sddm.conf
  /etc/default/grub
  /etc/mkinitcpio.conf
)

backup_os() {
  log "Saving OS settings"
  mkdir -p "$PROFILE_OS/etc" "$PROFILE_OS/ssh" "$PROFILE_OS/systemd"

  local file rel
  for file in "${OS_FILES[@]}"; do
    if [[ -r "$file" ]]; then
      rel="${file#/}"
      copy_file "$file" "$PROFILE_OS/$rel"
    elif [[ -f "$file" ]]; then
      warn "cannot read $file (need permissions); skipped"
    fi
  done

  if [[ -d /etc/sddm.conf.d ]]; then
    copy_tree /etc/sddm.conf.d "$PROFILE_OS/etc/sddm.conf.d"
  fi
  if [[ -d /etc/ssh/sshd_config.d ]]; then
    copy_tree /etc/ssh/sshd_config.d "$PROFILE_OS/etc/ssh/sshd_config.d"
  fi
  if [[ -d /etc/ssh/ssh_config.d ]]; then
    copy_tree /etc/ssh/ssh_config.d "$PROFILE_OS/etc/ssh/ssh_config.d"
  fi

  # User SSH: config + public keys only in the git tree. Private profiles skip
  # both: host names and key comments identify the owner.
  mkdir -p "$PROFILE_OS/ssh/user"
  if ! sanitize_enabled && [[ -f "$BOOTSTRAP_HOME/.ssh/config" || -L "$BOOTSTRAP_HOME/.ssh/config" ]]; then
    local cfg
    cfg="$(readlink -f "$BOOTSTRAP_HOME/.ssh/config")"
    copy_file "$cfg" "$PROFILE_OS/ssh/user/config"
  fi
  local pub
  shopt -s nullglob
  for pub in "$BOOTSTRAP_HOME/.ssh/"*.pub; do
    sanitize_enabled && break
    copy_file "$pub" "$PROFILE_OS/ssh/user/$(basename "$pub")"
  done
  shopt -u nullglob

  systemctl list-unit-files --state=enabled --no-legend --no-pager \
    | awk '{print $1}' > "$PROFILE_OS/systemd/system-enabled.txt" || true
  systemctl --user list-unit-files --state=enabled --no-legend --no-pager \
    | awk '{print $1}' > "$PROFILE_OS/systemd/user-enabled.txt" || true

  keep_absent_company "$PROFILE_OS/systemd/system-enabled.txt" "$PROFILE_DIR/os/systemd/system-enabled.txt" "${COMPANY_SERVICES[@]}"

  timedatectl show -p Timezone --value > "$PROFILE_OS/timezone.txt" 2>/dev/null || true
  sanitize_enabled || printf '%s\n' "$BOOTSTRAP_HOST" > "$PROFILE_OS/hostname.txt"
  backup_crontab
}

backup_crontab() {
  local dest="$PROFILE_OS/crontab.txt"
  log "Saving user crontab"
  if crontab -l > "$dest" 2>/dev/null; then
    return 0
  fi
  if [[ -r "/var/spool/cron/$BOOTSTRAP_USER" ]]; then
    copy_file "/var/spool/cron/$BOOTSTRAP_USER" "$dest"
    return 0
  fi
  : > "$dest"
  warn "no user crontab found"
}

restore_crontab() {
  local src="$PROFILE_OS/crontab.txt"
  [[ -f "$src" ]] || return 0
  if [[ ! -s "$src" ]]; then
    return 0
  fi
  log "Restoring user crontab"
  crontab "$src"
}

fstab_needs_secure() {
  local fstab="${1:-/etc/fstab}"
  [[ -f "$fstab" ]] || return 1
  grep -Eq 'credentials=.*\.secure|credentials=/home/.*/\.secure' "$fstab"
}

saved_mnt_fstab_lines() {
  local src="$1"
  awk '
    /^[[:space:]]*#/ { next }
    NF < 2 { next }
    $2 ~ /^\/mnt(\/|$)/ { print }
  ' "$src"
}

fstab_has_mountpoint() {
  local fstab="$1"
  local mountpoint="$2"
  awk -v mp="$mountpoint" '
    /^[[:space:]]*#/ { next }
    NF >= 2 && $2 == mp { found=1 }
    END { exit found ? 0 : 1 }
  ' "$fstab"
}

merge_saved_mnt_mounts() {
  local saved="$PROFILE_OS/etc/fstab"
  local line mountpoint
  local added=0
  local tmp

  [[ -f "$saved" ]] || return 0
  tmp="$(mktemp)"
  cat /etc/fstab > "$tmp"
  if [[ -s "$tmp" && "$(tail -c1 "$tmp" | wc -l)" -eq 0 ]]; then
    printf '\n' >> "$tmp"
  fi

  log "Saved /mnt mounts to add:"
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    mountpoint="$(awk '{print $2}' <<< "$line")"
    if fstab_has_mountpoint /etc/fstab "$mountpoint"; then
      log "Already present: $mountpoint"
      continue
    fi
    printf '  %s\n' "$line"
    printf '%s\n' "$line" >> "$tmp"
    added=1
  done < <(saved_mnt_fstab_lines "$saved")

  if [[ "$added" -eq 0 ]]; then
    rm -f "$tmp"
    log "No new /mnt mounts to add"
    return 0
  fi

  if confirm "Add these /mnt mounts to /etc/fstab?"; then
    sudo_cmd cp -a /etc/fstab "/etc/fstab.bak.$(date +%Y%m%d%H%M%S)"
    sudo_cmd cp "$tmp" /etc/fstab
    log "Added saved /mnt mounts to /etc/fstab"
  fi
  rm -f "$tmp"
}

prompt_fstab_and_secure() {
  log "Storage setup: add saved /mnt mounts and ~/.secure first"
  merge_saved_mnt_mounts

  if fstab_needs_secure /etc/fstab || fstab_needs_secure "$PROFILE_OS/etc/fstab"; then
    write_cifs_credentials
  fi

  if cold_enabled; then
    local mountpoint
    while IFS= read -r mountpoint; do
      [[ -n "$mountpoint" ]] || continue
      sudo_cmd mkdir -p "$mountpoint"
    done < <(saved_mnt_fstab_lines "$PROFILE_OS/etc/fstab" | awk '{print $2}')
    sudo_cmd mount -a || warn "mount -a reported errors; check credentials and network"
  else
    log "Profile $PROFILE does not use cold storage"
  fi
}

restore_pacman_conf() {
  local src="$PROFILE_OS/etc/pacman.conf"
  [[ "$RESTORE_SYSTEM" == "1" && -f "$src" ]] || return 0
  cmp -s "$src" /etc/pacman.conf && return 0
  if confirm "Restore pacman.conf (enables the saved repositories)?"; then
    sudo_cmd cp -a /etc/pacman.conf "/etc/pacman.conf.bak.$(date +%Y%m%d%H%M%S)"
    sudo_cmd cp "$src" /etc/pacman.conf
    sudo_cmd pacman -Syu --noconfirm
  fi
}

restore_system_services() {
  local list="$PROFILE_OS/systemd/system-enabled.txt"
  [[ "$RESTORE_SYSTEM" == "1" && -f "$list" ]] || return 0
  confirm "Enable the saved system services?" || return 0
  local unit
  while IFS= read -r unit; do
    [[ -n "$unit" && "$unit" != *@.* ]] || continue
    item_selected "$unit" "${COMPANY_SERVICES[@]}" || continue
    systemctl cat "$unit" >/dev/null 2>&1 || { warn "unit not installed: $unit"; continue; }
    systemctl is-enabled --quiet "$unit" && continue
    sudo_cmd systemctl enable "$unit" || warn "could not enable $unit"
  done < "$list"
}

restore_os() {
  log "Restoring remaining OS settings"

  if [[ -f "$PROFILE_OS/ssh/user/config" ]]; then
    mkdir -p "$BOOTSTRAP_HOME/.ssh"
    chmod 700 "$BOOTSTRAP_HOME/.ssh"
    copy_file "$PROFILE_OS/ssh/user/config" "$BOOTSTRAP_HOME/.ssh/config"
    chmod 600 "$BOOTSTRAP_HOME/.ssh/config"
  fi

  local pub
  shopt -s nullglob
  for pub in "$PROFILE_OS/ssh/user/"*.pub; do
    copy_file "$pub" "$BOOTSTRAP_HOME/.ssh/$(basename "$pub")"
  done
  shopt -u nullglob

  if [[ -f "$PROFILE_OS/etc/ssh/sshd_config" ]] && confirm "Restore sshd_config?"; then
    sudo_cmd cp -a /etc/ssh/sshd_config "/etc/ssh/sshd_config.bak.$(date +%Y%m%d%H%M%S)"
    sudo_cmd cp "$PROFILE_OS/etc/ssh/sshd_config" /etc/ssh/sshd_config
    sudo_cmd systemctl reload sshd || true
  fi

  if [[ -f "$PROFILE_OS/hostname.txt" ]] && confirm "Set hostname to $(cat "$PROFILE_OS/hostname.txt")?"; then
    sudo_cmd hostnamectl set-hostname "$(cat "$PROFILE_OS/hostname.txt")"
  fi
  if [[ -f "$PROFILE_OS/timezone.txt" ]] && confirm "Set timezone to $(cat "$PROFILE_OS/timezone.txt")?"; then
    sudo_cmd timedatectl set-timezone "$(cat "$PROFILE_OS/timezone.txt")"
  fi
  restore_crontab
}
