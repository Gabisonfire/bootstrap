#!/usr/bin/env bash
# Copy listed folders, skipping git repos owned by this user.

record_git_repo() {
  local path="$1"
  local remote
  remote="$(git_remote_url "$path")"
  printf '%s\t%s\n' "$path" "${remote:-}" >> "$PROFILE_DATA/git-repos.txt"
}

copy_folder_filtered() {
  local src="$1"
  local dest="$2"
  mkdir -p "$dest"
  local item base
  shopt -s dotglob nullglob
  for item in "$src"/*; do
    base="$(basename "$item")"
    [[ "$base" == "." || "$base" == ".." ]] && continue
    if [[ -d "$item" ]] && is_owned_git_repo "$item"; then
      record_git_repo "$item"
      log "skip git repo: $item"
      continue
    fi
    if [[ -d "$item" ]]; then
      copy_folder_filtered "$item" "$dest/$base"
    else
      copy_file "$item" "$dest/$base"
    fi
  done
  shopt -u dotglob nullglob
}

backup_folders() {
  log "Saving listed folders"
  : > "$PROFILE_DATA/git-repos.txt"
  mkdir -p "$PROFILE_DATA/folders"
  local folder dest
  for folder in "${FOLDERS[@]+"${FOLDERS[@]}"}"; do
    folder="${folder/#\~/$BOOTSTRAP_HOME}"
    if [[ ! -e "$folder" ]]; then
      warn "folder missing: $folder"
      continue
    fi
    if is_owned_git_repo "$folder"; then
      record_git_repo "$folder"
      log "skip git repo: $folder"
      continue
    fi
    dest="$PROFILE_DATA/folders/$(basename "$folder")"
    if [[ -d "$folder" ]]; then
      copy_folder_filtered "$folder" "$dest"
    else
      copy_file "$folder" "$dest"
    fi
  done
  sort -u "$PROFILE_DATA/git-repos.txt" -o "$PROFILE_DATA/git-repos.txt"
}

restore_folders() {
  log "Restoring listed folders and cloning recorded git repos"
  local folder dest
  for folder in "${FOLDERS[@]+"${FOLDERS[@]}"}"; do
    folder="${folder/#\~/$BOOTSTRAP_HOME}"
    dest="$PROFILE_DATA/folders/$(basename "$folder")"
    if [[ -d "$dest" ]]; then
      mkdir -p "$folder"
      rsync -a "$dest"/ "$folder"/
    fi
  done

  [[ -f "$PROFILE_DATA/git-repos.txt" ]] || return 0
  local path remote
  while IFS=$'\t' read -r path remote; do
    [[ -n "$path" ]] || continue
    if [[ -d "$path/.git" ]]; then
      log "git repo already present: $path"
      continue
    fi
    if [[ -z "$remote" ]]; then
      warn "no remote recorded for $path"
      continue
    fi
    mkdir -p "$(dirname "$path")"
    log "cloning $remote -> $path"
    git clone "$remote" "$path" || warn "clone failed: $remote"
  done < "$PROFILE_DATA/git-repos.txt"
}
