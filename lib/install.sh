#!/usr/bin/env bash
# Restore a profile onto a fresh Arch + KDE install.

run_install() {
  require_user
  [[ -d "$PROFILE_DIR" ]] || die "profile data missing: $PROFILE_DIR"

  log "Installing profile $PROFILE on $BOOTSTRAP_HOST"
  install_packages
  prompt_fstab_and_secure
  restore_os
  restore_kde
  restore_folders
  restore_bulk_assets
  restore_extras
  restore_or_prompt_secrets

  if have stow; then
    apply_stow 1
  else
    warn "stow missing; skip symlink restore"
  fi

  if confirm "Enable the daily git/cold backup timer?"; then
    install_timer
  fi

  log "Install finished. Reboot or re-login to load Plasma settings."
}
