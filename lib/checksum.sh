# Repo completeness checksums written by backup and checked after clone.

CHECKSUM_FILE=""

init_checksum_path() {
  CHECKSUM_FILE="$BOOTSTRAP_ROOT/CHECKSUMS"
}

verify_stow_tree() {
  [[ -d "$PROFILE_STOW" ]] || return 0
  local pkg rel dest count broken=0
  while IFS= read -r pkg; do
    [[ -n "$pkg" ]] || continue
    count="$(find "$PROFILE_STOW/$pkg" -type f | wc -l)"
    if [[ "$count" -eq 0 ]]; then
      warn "stow package has no files: $pkg"
      broken=1
    fi
  done < <(find "$PROFILE_STOW" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)

  if [[ -f "$PROFILE_STOW/MANIFEST" ]]; then
    while IFS=$'\t' read -r pkg rel _; do
      [[ -n "$pkg" && -n "$rel" ]] || continue
      dest="$PROFILE_STOW/$pkg/$rel"
      if [[ -d "$dest" ]]; then
        continue
      fi
      if [[ ! -e "$dest" ]]; then
        # Git does not store empty directories such as editor snippet folders.
        if [[ "$rel" == */snippets ]]; then
          continue
        fi
        warn "stow manifest path missing: $pkg/$rel"
        broken=1
      elif [[ -L "$dest" && ! -e "$dest" ]]; then
        warn "stow manifest path is a broken symlink: $pkg/$rel"
        broken=1
      fi
    done < "$PROFILE_STOW/MANIFEST"
  fi

  while IFS= read -r -d '' dest; do
    warn "broken stow symlink: ${dest#"$BOOTSTRAP_ROOT"/} -> $(readlink "$dest")"
    broken=1
  done < <(find "$PROFILE_STOW" -xtype l -print0 2>/dev/null)

  [[ "$broken" -eq 0 ]] || die "stow tree is incomplete"
}

write_repo_checksums() {
  need_cmd python3
  need_cmd git
  init_checksum_path
  log "Writing repository checksums"
  local count
  count="$(python3 "$BOOTSTRAP_LIB/checksum.py" write)"
  log "Checksummed $count files into CHECKSUMS"
}

verify_repo_checksums() {
  local mode="${1:-strict}"
  need_cmd python3
  need_cmd git
  init_checksum_path
  [[ -f "$CHECKSUM_FILE" ]] || die "missing CHECKSUMS; clone a backup that finished checksum verification"
  log "Verifying repository checksums"
  verify_stow_tree
  local count
  if [[ "$mode" == "strict" ]]; then
    count="$(python3 "$BOOTSTRAP_LIB/checksum.py" verify-strict)" || die "repository checksum verification failed"
  else
    count="$(python3 "$BOOTSTRAP_LIB/checksum.py" verify)" || die "repository checksum verification failed"
  fi
  log "Repository checksums match ($count files)"
}
