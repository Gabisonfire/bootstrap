#!/usr/bin/env bash
# Full profile backup.

run_backup() {
  local do_git="${1:-0}"
  local do_cold="${2:-0}"
  local do_live_stow="${3:-0}"
  local skip_checksum="${4:-0}"

  require_user
  ensure_dirs
  backup_packages
  backup_kde
  backup_os
  scan_symlinks
  backup_folders
  backup_extras
  backup_local_secrets

  if [[ "$do_live_stow" == "1" ]]; then
    convert_live_stow
  elif has_extra editors && have stow && [[ -d "$PROFILE_STOW/editors" ]]; then
    apply_stow_package editors 1
  fi

  # Drop folder is independent of the system snapshot.
  log "Backing up drop folder $DROP_BACKUP"
  if [[ "$do_cold" == "1" ]] && ! cold_enabled; then
    log "Profile $PROFILE has no cold storage; keeping local archives only"
    do_cold=0
  fi
  run_drop_backup "$do_cold"

  if [[ "$do_git" == "1" ]]; then
    ensure_git_repo
    assert_git_tree_clean
  fi

  if [[ "$skip_checksum" == "1" ]]; then
    log "Skipping repository checksums"
  else
    write_repo_checksums
    verify_repo_checksums strict
  fi

  if [[ "$do_git" == "1" ]]; then
    git_commit_push
  fi
  log "Backup finished for profile $PROFILE"
}
