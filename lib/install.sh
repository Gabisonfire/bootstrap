#!/usr/bin/env bash
# Restore a profile onto a fresh Arch + KDE install.

run_install() {
  require_user
  [[ -d "$PROFILE_DIR" ]] || die "profile data missing: $PROFILE_DIR"

  log "Installing profile $PROFILE on $BOOTSTRAP_HOST"
  # Before anything else: a backup after a partial install must know.
  mark_layers
  remember_private_host
  if ! layer_selected base; then
    install_company_only
    return 0
  fi
  restore_pacman_conf
  install_packages
  sanitize_enabled || prompt_fstab_and_secure
  restore_os
  restore_kde
  if [[ "$FILE_MANAGER" == "thunar" ]]; then
    set_default_file_manager
    set_thunar_shortcut
  fi
  sanitize_enabled || restore_folders
  sanitize_enabled || restore_bulk_assets
  restore_extras
  sanitize_enabled || restore_or_prompt_secrets
  install_oh_my_zsh
  set_login_shell

  need_cmd stow
  apply_stow 1
  restore_system_services
  if sanitize_enabled; then prompt_profile_secrets; fi

  if confirm "Enable the daily git/cold backup timer?"; then
    install_timer
  fi

  log "Install finished. Login shell is $(login_shell_path). Log out and back in to start zsh and reload Plasma settings."
}

# The company layer on top of an installed base.
install_company_only() {
  install_packages
  restore_extras
  apply_stow 1
  restore_system_services
  if sanitize_enabled; then prompt_profile_secrets; fi
  log "Company layer installed. Open a new terminal to load it."
}
