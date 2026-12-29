#!/usr/bin/env bash
# Optional extras selected per profile.

backup_look() {
  log "Saving look-and-feel assets"
  local dest="$PROFILE_DATA/look"
  mkdir -p "$dest"
  copy_tree "$BOOTSTRAP_HOME/.icons" "$dest/home-icons"
  copy_tree "$BOOTSTRAP_HOME/.themes" "$dest/home-themes"
  copy_tree "$BOOTSTRAP_HOME/.fonts" "$dest/home-fonts"
  copy_tree "$BOOTSTRAP_HOME/.local/share/icons" "$dest/share-icons"
  copy_tree "$BOOTSTRAP_HOME/.local/share/wallpapers" "$dest/wallpapers"
  copy_tree "$BOOTSTRAP_HOME/.local/share/fonts" "$dest/share-fonts"
  copy_tree "$BOOTSTRAP_HOME/.local/share/aurorae" "$dest/aurorae"
  copy_tree "$BOOTSTRAP_HOME/.local/share/color-schemes" "$dest/color-schemes"
  copy_file "$BOOTSTRAP_HOME/.face" "$dest/face"
  copy_file "$BOOTSTRAP_HOME/.config/kdeglobals" "$dest/kdeglobals"
}

restore_look() {
  local dest="$PROFILE_DATA/look"
  local bulk="$BULK_DIR/look"
  [[ -d "$dest" || -d "$bulk" ]] || return 0
  log "Restoring look-and-feel assets"
  if [[ -d "$dest/home-icons" ]]; then
    copy_tree "$dest/home-icons" "$BOOTSTRAP_HOME/.icons"
  elif [[ -d "$bulk/home-icons" ]]; then
    copy_tree "$bulk/home-icons" "$BOOTSTRAP_HOME/.icons"
  fi
  [[ -d "$dest/home-themes" ]] && copy_tree "$dest/home-themes" "$BOOTSTRAP_HOME/.themes"
  [[ -d "$dest/home-fonts" ]] && copy_tree "$dest/home-fonts" "$BOOTSTRAP_HOME/.fonts"
  if [[ -d "$dest/share-icons" ]]; then
    copy_tree "$dest/share-icons" "$BOOTSTRAP_HOME/.local/share/icons"
  elif [[ -d "$bulk/share-icons" ]]; then
    copy_tree "$bulk/share-icons" "$BOOTSTRAP_HOME/.local/share/icons"
  fi
  [[ -d "$dest/wallpapers" ]] && copy_tree "$dest/wallpapers" "$BOOTSTRAP_HOME/.local/share/wallpapers"
  [[ -d "$dest/share-fonts" ]] && copy_tree "$dest/share-fonts" "$BOOTSTRAP_HOME/.local/share/fonts"
  [[ -d "$dest/aurorae" ]] && copy_tree "$dest/aurorae" "$BOOTSTRAP_HOME/.local/share/aurorae"
  [[ -d "$dest/color-schemes" ]] && copy_tree "$dest/color-schemes" "$BOOTSTRAP_HOME/.local/share/color-schemes"
  [[ -f "$dest/face" ]] && copy_file "$dest/face" "$BOOTSTRAP_HOME/.face"
}

stow_editor_path() {
  local live="$1"
  [[ -e "$live" || -L "$live" ]] || return 0
  local real
  real="$(readlink -f "$live" 2>/dev/null || true)"
  [[ -n "$real" && -e "$real" ]] || return 0
  if [[ "$real" == "$PROFILE_STOW"/* ]]; then
    local rel="${live#"$BOOTSTRAP_HOME"/}"
    printf '%s\t%s\t%s\n' "editors" "$rel" "$real" >> "$PROFILE_STOW/MANIFEST"
    return 0
  fi
  record_stow_item "$live" "$real"
}

backup_editors() {
  log "Saving Cursor / VS Code settings into the stow tree"
  mkdir -p "$PROFILE_STOW/editors" "$PROFILE_DATA/editors"
  local path
  for path in \
    "$BOOTSTRAP_HOME/.config/Cursor/User/settings.json" \
    "$BOOTSTRAP_HOME/.config/Cursor/User/keybindings.json" \
    "$BOOTSTRAP_HOME/.config/Cursor/User/snippets" \
    "$BOOTSTRAP_HOME/.config/Code/User/settings.json" \
    "$BOOTSTRAP_HOME/.config/Code/User/keybindings.json" \
    "$BOOTSTRAP_HOME/.config/Code/User/snippets"
  do
    stow_editor_path "$path"
  done
  if have cursor; then
    cursor --list-extensions > "$PROFILE_DATA/editors/cursor-extensions.txt" 2>/dev/null || true
  fi
  if have code; then
    code --list-extensions > "$PROFILE_DATA/editors/code-extensions.txt" 2>/dev/null || true
  fi
  local editor
  for editor in cursor code; do
    keep_absent_company "$PROFILE_DATA/editors/$editor-extensions.txt" \
      "$PROFILE_DIR/data/editors/$editor-extensions.txt" "${COMPANY_EXTENSIONS[@]}"
  done
  rm -rf "$PROFILE_DATA/editors/cursor" "$PROFILE_DATA/editors/code"
}

restore_editors() {
  log "Installing recorded editor extensions"
  local ext
  if [[ -f "$PROFILE_DATA/editors/cursor-extensions.txt" ]] && have cursor; then
    while IFS= read -r ext; do
      item_selected "$ext" "${COMPANY_EXTENSIONS[@]}" || continue
      [[ -n "$ext" ]] && cursor --install-extension "$ext" || true
    done < "$PROFILE_DATA/editors/cursor-extensions.txt"
  fi
  if [[ -f "$PROFILE_DATA/editors/code-extensions.txt" ]] && have code; then
    while IFS= read -r ext; do
      item_selected "$ext" "${COMPANY_EXTENSIONS[@]}" || continue
      [[ -n "$ext" ]] && code --install-extension "$ext" || true
    done < "$PROFILE_DATA/editors/code-extensions.txt"
  fi
}

backup_localbin() {
  log "Saving custom ~/.local/bin scripts"
  local dest="$PROFILE_DATA/localbin"
  mkdir -p "$dest"
  local name src
  if [[ "${#LOCAL_BIN_INCLUDE[@]}" -gt 0 ]]; then
    for name in "${LOCAL_BIN_INCLUDE[@]}"; do
      src="$BOOTSTRAP_HOME/.local/bin/$name"
      [[ -e "$src" ]] && copy_file "$src" "$dest/$name"
    done
  fi
}

restore_localbin() {
  local dest="$PROFILE_DATA/localbin"
  [[ -d "$dest" ]] || return 0
  mkdir -p "$BOOTSTRAP_HOME/.local/bin"
  rsync -a "$dest"/ "$BOOTSTRAP_HOME/.local/bin"/
}

backup_local_secrets() {
  # kube/aws/gnupg and SSH private keys stay out of git and out of _backup.
  log "Saving local-only secrets snapshot"
  local dest="$SECRETS_DIR"
  mkdir -p "$dest"
  chmod 700 "$dest"
  if has_extra kube_aws; then
    [[ -d "$BOOTSTRAP_HOME/.kube" ]] && copy_tree "$BOOTSTRAP_HOME/.kube" "$dest/kube"
    [[ -d "$BOOTSTRAP_HOME/.aws" ]] && copy_tree "$BOOTSTRAP_HOME/.aws" "$dest/aws"
    [[ -d "$BOOTSTRAP_HOME/.gnupg" ]] && copy_tree "$BOOTSTRAP_HOME/.gnupg" "$dest/gnupg"
  fi
  if [[ -d "$BOOTSTRAP_HOME/.ssh" ]]; then
    mkdir -p "$dest/ssh"
    rsync -rltD --copy-links --no-owner --no-group "$BOOTSTRAP_HOME/.ssh"/ "$dest/ssh"/
  fi
  [[ -f "$BOOTSTRAP_HOME/.secure" ]] && copy_file "$BOOTSTRAP_HOME/.secure" "$dest/secure"
  chmod -R go-rwx "$dest" || true
}

restore_local_secrets() {
  restore_or_prompt_secrets
}

backup_krew() {
  local dir="$BOOTSTRAP_HOME/.krew/receipts"
  if ! layer_present company; then
    [[ ! -f "$PROFILE_DIR/data/krew.txt" ]] || copy_file "$PROFILE_DIR/data/krew.txt" "$PROFILE_DATA/krew.txt"
    return 0
  fi
  [[ -d "$dir" ]] || return 0
  find "$dir" -name '*.yaml' ! -name krew.yaml -printf '%f\n' | sed 's/\.yaml$//' | sort > "$PROFILE_DATA/krew.txt"
}

restore_krew() {
  [[ -s "$PROFILE_DATA/krew.txt" ]] && have krew || return 0
  log "Installing kubectl plugins"
  krew update || true
  krew install < "$PROFILE_DATA/krew.txt" || warn "some kubectl plugins failed"
}

backup_extras() {
  if has_extra look; then backup_look; fi
  if has_extra localbin; then backup_localbin; fi
  if has_extra krew; then backup_krew; fi
}

install_oh_my_zsh() {
  local dest="$BOOTSTRAP_HOME/.oh-my-zsh"
  local zshrc="$PROFILE_STOW/shell/.zshrc"

  [[ -f "$zshrc" ]] || return 0
  grep -q 'oh-my-zsh' "$zshrc" || return 0

  if [[ -f "$dest/oh-my-zsh.sh" ]]; then
    log "oh-my-zsh already present at $dest"
    return 0
  fi

  need_cmd git
  log "Installing oh-my-zsh"
  rm -rf "$dest"
  git clone --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$dest"
}

login_shell_path() {
  getent passwd "$BOOTSTRAP_USER" | cut -d: -f7
}

set_login_shell() {
  local zshrc="$PROFILE_STOW/shell/.zshrc"
  local zsh_bin current

  [[ -f "$zshrc" ]] || return 0
  need_cmd zsh
  need_cmd chsh
  zsh_bin="$(readlink -f "$(command -v zsh)")"
  current="$(login_shell_path)"

  if [[ "$(readlink -f "$current" 2>/dev/null || printf '%s' "$current")" == "$zsh_bin" ]]; then
    log "Login shell already $zsh_bin"
    return 0
  fi

  local shell_entry="$zsh_bin"
  if ! grep -qx "$shell_entry" /etc/shells; then
    if grep -qx /usr/bin/zsh /etc/shells; then
      shell_entry=/usr/bin/zsh
    elif grep -qx /bin/zsh /etc/shells; then
      shell_entry=/bin/zsh
    else
      die "$zsh_bin is not listed in /etc/shells"
    fi
  fi

  log "Changing login shell from $current to $shell_entry"
  sudo_cmd chsh -s "$shell_entry" "$BOOTSTRAP_USER"
  current="$(login_shell_path)"
  if [[ "$(readlink -f "$current" 2>/dev/null || printf '%s' "$current")" != "$zsh_bin" ]]; then
    die "login shell is still $current after chsh"
  fi
  log "Login shell is now $current. Log out and back in; this terminal stays on the old shell until then."
}

restore_extras() {
  if has_extra look && layer_selected base; then restore_look; fi
  if has_extra editors; then restore_editors; fi
  if has_extra localbin && layer_selected base; then restore_localbin; fi
  if has_extra krew && layer_selected company; then restore_krew; fi
}
