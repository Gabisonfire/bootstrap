#!/usr/bin/env bash
# Full profile backup.

run_backup() {
  local do_git="${1:-0}"
  local do_cold="${2:-0}"
  local do_live_stow="${3:-0}"

  require_user
  if sanitize_enabled && [[ "$do_live_stow" == "1" ]]; then
    die "profile $PROFILE never links live files to its stripped copies"
  fi
  layer_present base || die "the base layer is not installed here; backup would save an incomplete profile"
  [[ -f "$LAYER_STATE" ]] || mark_layers
  ensure_dirs
  begin_private_stage
  backup_packages
  backup_kde
  backup_os
  if sanitize_enabled; then capture_stow_includes; else scan_symlinks; fi
  # Private profiles save configs only, never folders or documents.
  sanitize_enabled || backup_folders
  backup_extras
  sanitize_enabled || backup_local_secrets
  publish_private_stage data stow os kde packages

  if [[ "$do_live_stow" == "1" ]]; then
    convert_live_stow
  elif ! sanitize_enabled && has_extra editors && have stow && [[ -d "$PROFILE_STOW/editors" ]]; then
    apply_stow_package editors 1
  fi

  # Drop folder is independent of the system snapshot.
  sanitize_enabled || log "Backing up drop folder $DROP_BACKUP"
  if [[ "$do_cold" == "1" ]] && ! cold_enabled && ! sanitize_enabled; then
    log "Profile $PROFILE has no cold storage; keeping local archives only"
    do_cold=0
  fi
  sanitize_enabled || run_drop_backup "$do_cold"

  if [[ "$do_git" == "1" ]]; then
    ensure_git_repo
    assert_git_tree_clean
  fi
  sanitize_enabled && assert_no_private_data

  if [[ "$do_git" == "1" ]]; then
    git_commit_push
  fi
  log "Backup finished for profile $PROFILE"
}
