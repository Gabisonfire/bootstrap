#!/usr/bin/env bash
# Restore a profile onto a fresh Arch + KDE install.

run_install() {
  local skip_checksum="${1:-0}"
  require_user
  [[ -d "$PROFILE_DIR" ]] || die "profile data missing: $PROFILE_DIR"
  if [[ "$skip_checksum" == "1" ]]; then
    log "Skipping repository checksum verification"
  else
    verify_repo_checksums pull
  fi

  log "Installing profile $PROFILE on $BOOTSTRAP_HOST"
  install_packages
  prompt_fstab_and_secure
  restore_os
  restore_kde
  set_default_file_manager
  set_thunar_shortcut
  restore_folders
  restore_bulk_assets
  restore_extras
  restore_or_prompt_secrets
  install_oh_my_zsh
  set_login_shell

  need_cmd stow
  apply_stow 1

  if confirm "Enable the daily git/cold backup timer?"; then
    install_timer
  fi

  log "Install finished. Login shell is $(login_shell_path). Log out and back in to start zsh and reload Plasma settings."
}
