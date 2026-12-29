#!/usr/bin/env bash
# Commit stripped profile data to the private git repo.

ensure_git_repo() {
  if [[ ! -d "$BOOTSTRAP_ROOT/.git" ]]; then
    log "Initializing git repo in $BOOTSTRAP_ROOT"
    git -C "$BOOTSTRAP_ROOT" init -b "${GIT_BRANCH:-master}"
  fi
  if [[ -n "${GIT_REMOTE:-}" ]]; then
    if git -C "$BOOTSTRAP_ROOT" remote get-url origin >/dev/null 2>&1; then
      git -C "$BOOTSTRAP_ROOT" remote set-url origin "$GIT_REMOTE"
    else
      git -C "$BOOTSTRAP_ROOT" remote add origin "$GIT_REMOTE"
    fi
  fi
  # Repo-local identity, so the global one never lands in commit metadata.
  if [[ -n "${GIT_COMMIT_EMAIL:-}" ]]; then
    git -C "$BOOTSTRAP_ROOT" config user.name "$GIT_COMMIT_NAME"
    git -C "$BOOTSTRAP_ROOT" config user.email "$GIT_COMMIT_EMAIL"
  fi
}

git_commit_push() {
  sanitize_enabled && assert_private_identity
  git -C "$BOOTSTRAP_ROOT" add -A
  if git -C "$BOOTSTRAP_ROOT" diff --cached --quiet; then
    log "Git backup: nothing new to commit"
  else
    local host="$BOOTSTRAP_HOST "
    sanitize_enabled && host=""
    git -C "$BOOTSTRAP_ROOT" commit -m "backup ${PROFILE} ${host}$(date -Iseconds)"
  fi
  if git -C "$BOOTSTRAP_ROOT" remote get-url origin >/dev/null 2>&1; then
    local branch="${GIT_BRANCH:-master}"
    # Home and work machines both push master: land on the latest remote first.
    if git -C "$BOOTSTRAP_ROOT" ls-remote --exit-code origin "refs/heads/$branch" >/dev/null 2>&1; then
      if git -C "$BOOTSTRAP_ROOT" fetch -q origin "$branch" \
        && ! git -C "$BOOTSTRAP_ROOT" merge-base --is-ancestor FETCH_HEAD HEAD; then
        git -C "$BOOTSTRAP_ROOT" rebase FETCH_HEAD || {
          git -C "$BOOTSTRAP_ROOT" rebase --abort
          warn "rebase onto origin/$branch failed; local commit kept, push skipped"
          return 0
        }
      fi
    fi
    log "Pushing to origin $branch"
    git -C "$BOOTSTRAP_ROOT" push -u origin "HEAD:$branch" \
      || warn "git push failed; local commit kept"
  else
    warn "no git remote configured"
  fi
}

git_backup() {
  ensure_git_repo
  assert_git_tree_clean
  git_commit_push
}

install_timer() {
  local unit_dir="$BOOTSTRAP_HOME/.config/systemd/user"
  mkdir -p "$unit_dir"
  copy_file "$BOOTSTRAP_ROOT/systemd/user/bootstrap-backup.service" "$unit_dir/bootstrap-backup.service"
  # Name the profile: an unmapped hostname would otherwise fall back to home.
  sed -i "s|^ExecStart=.*|& --profile $PROFILE|" "$unit_dir/bootstrap-backup.service"
  copy_file "$BOOTSTRAP_ROOT/systemd/user/bootstrap-backup.timer" "$unit_dir/bootstrap-backup.timer"
  systemctl --user daemon-reload
  systemctl --user enable --now bootstrap-backup.timer
  log "Enabled daily user timer bootstrap-backup.timer"
  if have loginctl; then
    sudo_cmd loginctl enable-linger "$BOOTSTRAP_USER" || warn "could not enable linger; timer runs while you are logged in"
  fi
}
