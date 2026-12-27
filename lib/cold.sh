#!/usr/bin/env bash
# Compress and incrementally sync the Documents/_backup drop folder.

ensure_drop_backup() {
  mkdir -p "$DROP_BACKUP"
  if [[ ! -f "$DROP_BACKUP/README.txt" ]]; then
    cat > "$DROP_BACKUP/README.txt" <<'EOF'
Drop files here that you want kept.
The bootstrap backup compresses this folder and syncs it to cold storage.
System settings live in the bootstrap git repo, not in this folder.
EOF
  fi
}

compress_drop_backup() {
  need_cmd zstd
  ensure_drop_backup
  local stamp archive
  stamp="$(date +%Y%m%d-%H%M%S)"
  archive="$DROP_ARCHIVES/drop-${BOOTSTRAP_HOST}-${stamp}.tar.zst"
  mkdir -p "$DROP_ARCHIVES"
  log "Compressing $DROP_BACKUP -> $archive"
  tar -C "$(dirname "$DROP_BACKUP")" -cf - "$(basename "$DROP_BACKUP")" | zstd -T0 -q -o "$archive"
  prune_drop_archives "$DROP_ARCHIVES"
}

prune_drop_archives() {
  local dir="$1"
  local keep="${KEEP_ARCHIVES:-14}"
  mapfile -t archives < <(ls -1t "$dir"/drop-*.tar.zst 2>/dev/null || true)
  local i
  for ((i = keep; i < ${#archives[@]}; i++)); do
    rm -f "${archives[$i]}"
  done
}

sync_drop_cold() {
  local dest="$COLD_ROOT/_backup"
  if ! cold_enabled; then
    log "Profile $PROFILE skips cold storage"
    return 0
  fi
  if [[ ! -d "$COLD_ROOT" ]]; then
    warn "cold storage not mounted at $COLD_ROOT; local drop archives kept"
    return 0
  fi
  ensure_drop_backup
  log "Syncing $DROP_BACKUP to $dest"
  mkdir -p "$dest/current" "$dest/archives"
  # Incremental live copy of whatever was dropped in the folder.
  rsync -rltD --delete --no-owner --no-group \
    "$DROP_BACKUP"/ "$dest/current"/ \
    || warn "cold _backup current sync reported errors"
  rsync -rltD --no-owner --no-group \
    "$DROP_ARCHIVES"/ "$dest/archives"/ \
    || warn "cold _backup archive sync reported errors"
  prune_drop_archives "$dest/archives"
  printf '%s\n' "$(date -Iseconds) ${BOOTSTRAP_HOST}" > "$dest/LAST_SYNC" || true
}

sync_secrets_cold() {
  local dest="$COLD_ROOT/$BOOTSTRAP_HOST/$PROFILE/secrets"
  [[ -d "$SECRETS_DIR" ]] || return 0
  if ! cold_enabled; then
    return 0
  fi
  if [[ ! -d "$COLD_ROOT" ]]; then
    warn "cold storage not mounted; local secrets snapshot kept"
    return 0
  fi
  log "Syncing local-only secrets to $dest"
  mkdir -p "$dest"
  rsync -rltD --delete --copy-links --no-owner --no-group "$SECRETS_DIR"/ "$dest"/ \
    || warn "cold secrets sync reported errors"
}

stage_bulk_assets() {
  log "Staging large non-git assets and secrets"
  mkdir -p "$BULK_DIR/look" "$BULK_DIR/secrets"
  local name
  for name in home-icons share-icons; do
    if [[ -d "$PROFILE_DATA/look/$name" ]]; then
      copy_tree "$PROFILE_DATA/look/$name" "$BULK_DIR/look/$name"
    fi
  done
  if [[ -d "$SECRETS_DIR" ]]; then
    copy_tree "$SECRETS_DIR" "$BULK_DIR/secrets"
    chmod -R go-rwx "$BULK_DIR/secrets" || true
  fi
}

compress_bulk_backup() {
  need_cmd zstd
  stage_bulk_assets
  local stamp archive
  stamp="$(date +%Y%m%d-%H%M%S)"
  archive="$BULK_ARCHIVES/bulk-${BOOTSTRAP_HOST}-${PROFILE}-${stamp}.tar.zst"
  mkdir -p "$BULK_ARCHIVES"
  log "Compressing large assets and secrets -> $archive"
  tar -C "$BULK_DIR" -cf - . | zstd -T0 -q -o "$archive"
  prune_bulk_archives "$BULK_ARCHIVES"
}

prune_bulk_archives() {
  local dir="$1"
  local keep="${KEEP_ARCHIVES:-14}"
  mapfile -t archives < <(ls -1t "$dir"/bulk-*.tar.zst 2>/dev/null || true)
  local i
  for ((i = keep; i < ${#archives[@]}; i++)); do
    rm -f "${archives[$i]}"
  done
}

sync_bulk_cold() {
  local dest="$COLD_ROOT/$BOOTSTRAP_HOST/$PROFILE/bulk"
  if ! cold_enabled; then
    return 0
  fi
  if [[ ! -d "$COLD_ROOT" ]]; then
    warn "cold storage not mounted at $COLD_ROOT; local bulk archives kept"
    return 0
  fi
  log "Syncing large assets and secrets to $dest"
  mkdir -p "$dest/archives"
  rsync -rltD --no-owner --no-group \
    "$BULK_ARCHIVES"/ "$dest/archives"/ \
    || warn "cold bulk archive sync reported errors"
  prune_bulk_archives "$dest/archives"
  printf '%s\n' "$(date -Iseconds) ${BOOTSTRAP_HOST} ${PROFILE}" > "$dest/LAST_SYNC" || true
}

latest_bulk_archive() {
  local dir="$1"
  [[ -d "$dir" ]] || return 0
  ls -1t "$dir"/bulk-*.tar.zst 2>/dev/null | head -n1 || true
}

restore_bulk_assets() {
  mkdir -p "$BULK_DIR"
  if [[ -d "$BULK_DIR/look/home-icons" || -d "$BULK_DIR/secrets" ]]; then
    log "Using local bulk snapshot in $BULK_DIR"
  else
    local archive=""
    archive="$(latest_bulk_archive "$BULK_ARCHIVES")"
    if [[ -z "$archive" ]] && cold_mounted; then
      archive="$(latest_bulk_archive "$COLD_ROOT/$BOOTSTRAP_HOST/$PROFILE/bulk/archives")"
    fi
    if [[ -n "$archive" && -f "$archive" ]]; then
      log "Extracting bulk snapshot $archive"
      zstd -dc "$archive" | tar -C "$BULK_DIR" -xf -
    else
      warn "no bulk snapshot found for icons and secrets"
      return 0
    fi
  fi
  if [[ -d "$BULK_DIR/secrets" && ! -d "$SECRETS_DIR/ssh" ]]; then
    mkdir -p "$SECRETS_DIR"
    copy_tree "$BULK_DIR/secrets" "$SECRETS_DIR"
  fi
}

run_drop_backup() {
  local do_cold="${1:-0}"
  compress_drop_backup
  compress_bulk_backup
  if [[ "$do_cold" == "1" ]]; then
    sync_drop_cold
    sync_secrets_cold
    sync_bulk_cold
  fi
}
