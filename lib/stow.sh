#!/usr/bin/env bash
# Discover user symlinks and maintain a GNU Stow tree.

stow_package_for() {
  local rel="$1"
  case "$rel" in
    .zshrc|.bashrc|.zprofile|.profile|.config/starship.toml) printf 'shell\n' ;;
    .ssh|.ssh/*) printf 'ssh\n' ;;
    .config/terminator|.config/terminator/*) printf 'terminator\n' ;;
    .config/waybar|.config/waybar/*) printf 'waybar\n' ;;
    .config/Cursor|.config/Cursor/*|.config/Code|.config/Code/*) printf 'editors\n' ;;
    .gitconfig) printf 'git\n' ;;
    *)
      local first="${rel%%/*}"
      first="${first#.}"
      first="${first//[^A-Za-z0-9._-]/_}"
      printf '%s\n' "${first:-misc}"
      ;;
  esac
}

rel_from_home() {
  local path="$1"
  path="$(readlink -f "$path" 2>/dev/null || printf '%s' "$path")"
  if [[ "$path" == "$BOOTSTRAP_HOME" ]]; then
    printf '.\n'
  elif [[ "$path" == "$BOOTSTRAP_HOME"/* ]]; then
    printf '%s\n' "${path#"$BOOTSTRAP_HOME"/}"
  else
    return 1
  fi
}

copy_into_stow() {
  local src="$1"
  local dest="$2"
  [[ -e "$src" || -L "$src" ]] || return 0
  # Never copy a stow file onto itself.
  if [[ "$(readlink -f "$src" 2>/dev/null || true)" == "$(readlink -f "$dest" 2>/dev/null || true)" ]]; then
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  if [[ -d "$src" && ! -L "$src" ]]; then
    mkdir -p "$dest"
    rsync -rltDL --delete --no-owner --no-group \
      --exclude '.git/' \
      --exclude '.cache/' \
      --exclude '*.bootstrap-bak' \
      "$src"/ "$dest"/
  else
    cp -aL "$src" "$dest"
  fi
}

record_stow_item() {
  local live="$1"
  local real="$2"
  local rel pkg dest
  rel="${live#"$BOOTSTRAP_HOME"/}"
  pkg="$(stow_package_for "$rel")"
  dest="$PROFILE_STOW/$pkg/$rel"
  copy_into_stow "$real" "$dest"
  printf '%s\t%s\t%s\n' "$pkg" "$rel" "$real" >> "$PROFILE_STOW/MANIFEST"
}

inside_owned_git_repo() {
  local path="$1"
  local dir
  dir="$(dirname "$path")"
  while [[ "$dir" == "$BOOTSTRAP_HOME"/* ]]; do
    if is_owned_git_repo "$dir"; then
      return 0
    fi
    dir="$(dirname "$dir")"
  done
  return 1
}

scan_symlinks() {
  log "Scanning home for config symlinks"
  mkdir -p "$PROFILE_STOW"
  : > "$PROFILE_STOW/MANIFEST"

  local link target real
  while IFS= read -r -d '' link; do
    path_is_skipped "$link" && continue
    inside_owned_git_repo "$link" && continue
    case "$link" in
      */node_modules/*|*/.git/*|*/.local/share/icons/*|*/.local/share/umu/*|*/.var/*|*/.vst/*|*/.config/systemd/*|*/.config/xfce4/*|*/.config/menus/*)
        continue
        ;;
    esac
    # Theme-internal and similar relative links are not user config.
    if [[ "$(dirname "$link")" == "$(dirname "$(readlink -f "$link")")" ]]; then
      continue
    fi
    target="$(readlink "$link" || true)"
    [[ -n "$target" ]] || continue
    real="$(readlink -f "$link" 2>/dev/null || true)"
    [[ -n "$real" && -e "$real" ]] || continue
    # Already managed by this stow tree: keep the package file, do not follow
    # the live symlink back onto itself.
    if [[ "$real" == "$PROFILE_STOW"/* ]]; then
      rel="${link#"$BOOTSTRAP_HOME"/}"
      pkg="$(stow_package_for "$rel")"
      printf '%s\t%s\t%s\n' "$pkg" "$rel" "$real" >> "$PROFILE_STOW/MANIFEST"
      continue
    fi
    path_is_skipped "$real" && continue
    case "$real" in
      /usr/*|/tmp/*|/proc/*|/sys/*|/dev/*|/run/*) continue ;;
    esac
    case "$(basename "$link")" in
      SingletonCookie|SingletonLock|SingletonSocket|lock|LOCK) continue ;;
    esac
    # Stay inside this user's files.
    [[ "$real" == "$BOOTSTRAP_HOME"/* ]] || continue
    # Skip nested owned git repos as whole trees; individual config files are fine.
    if [[ -d "$real" ]] && is_owned_git_repo "$real"; then
      continue
    fi
    record_stow_item "$link" "$real"
  done < <(find "$BOOTSTRAP_HOME" "$BOOTSTRAP_HOME/.config" "$BOOTSTRAP_HOME/.ssh" "$BOOTSTRAP_HOME/.local" \
      -maxdepth 4 \
      \( -path "$BOOTSTRAP_HOME/.cache" \
      -o -path "$BOOTSTRAP_HOME/.git" \
      -o -path "$BOOTSTRAP_HOME/.local/share/Trash" \
      -o -path "$BOOTSTRAP_HOME/.local/share/icons" \
      -o -path "$BOOTSTRAP_HOME/Documents" \
      -o -path "$BOOTSTRAP_HOME/Downloads" \
      -o -path "$BOOTSTRAP_HOME/Arch-Hyprland" \
      -o -path "$BOOTSTRAP_HOME/.icons" \
      -o -path "$BOOTSTRAP_HOME/.wine" \
      -o -path "$BOOTSTRAP_HOME/micromamba" \
      -o -path "$BOOTSTRAP_HOME/.steam" \
      -o -name node_modules \
      -o -name .git \
      \) -prune -o -type l -print0 2>/dev/null)

  if has_extra dotfiles; then
    local extra
    for extra in .zshrc .bashrc .gitconfig .config/starship.toml .nanorc; do
      if [[ -e "$BOOTSTRAP_HOME/$extra" || -L "$BOOTSTRAP_HOME/$extra" ]]; then
        real="$(readlink -f "$BOOTSTRAP_HOME/$extra" 2>/dev/null || true)"
        [[ -n "$real" && -e "$real" ]] || continue
        if [[ "$real" == "$PROFILE_STOW"/* ]]; then
          printf '%s\t%s\t%s\n' "$(stow_package_for "$extra")" "$extra" "$real" >> "$PROFILE_STOW/MANIFEST"
          continue
        fi
        record_stow_item "$BOOTSTRAP_HOME/$extra" "$real"
      fi
    done
    if [[ -d "$BOOTSTRAP_HOME/.oh-my-zsh/custom" ]]; then
      mkdir -p "$PROFILE_STOW/shell/.oh-my-zsh"
      rsync -rltL --delete --exclude '.git/' --exclude '*.bootstrap-bak' \
        "$BOOTSTRAP_HOME/.oh-my-zsh/custom"/ "$PROFILE_STOW/shell/.oh-my-zsh/custom"/
    fi
  fi

  # SSH config belongs in the stow tree; private keys never do.
  if [[ -e "$BOOTSTRAP_HOME/.ssh/config" ]]; then
    real="$(readlink -f "$BOOTSTRAP_HOME/.ssh/config")"
    record_stow_item "$BOOTSTRAP_HOME/.ssh/config" "$real"
  fi

  if has_extra editors; then
    backup_editors
  fi

  sort -u "$PROFILE_STOW/MANIFEST" -o "$PROFILE_STOW/MANIFEST"
  materialize_stow_tree
  log "Stow manifest entries: $(wc -l < "$PROFILE_STOW/MANIFEST")"
}

# Usage: link_tree <stow dir>. Links every package into home, file by file.
link_tree() {
  local tree="$1"
  local src rel live pkg
  local pkgs=() dirs=()
  need_cmd stow
  for pkg in "$tree"/*/; do
    [[ -d "$pkg" ]] || continue
    pkgs+=("$(basename "$pkg")")
    dirs+=("${pkg%/}")
  done
  [[ "${#pkgs[@]}" -gt 0 ]] || return 0
  while IFS= read -r -d '' src; do
    rel="${src#"$tree"/*/}"
    live="$BOOTSTRAP_HOME/$rel"
    [[ "$(readlink -f "$live" 2>/dev/null || true)" == "$src" ]] && continue
    if [[ -L "$live" ]]; then
      rm -f "$live"
    elif [[ -e "$live" ]]; then
      mv --backup=numbered "$live" "$live.bootstrap-bak"
    fi
  done < <(find "${dirs[@]}" -type f -print0)
  for pkg in "${pkgs[@]}"; do
    # --no-folding: a linked directory would pull unrelated new files in here.
    stow --no-folding -d "$tree" -t "$BOOTSTRAP_HOME" -R "$pkg"
  done
  log "Linked ${pkgs[*]} from $tree"
}

# Base files come from the stripped copies. The private dotfiles repo goes
# last, so its full versions win.
link_live_stow() {
  if layer_selected base; then link_tree "$LIVE_STOW"; fi
  if [[ -n "$DOTFILES_DIR" && -d "$DOTFILES_DIR/.git" ]]; then link_tree "$DOTFILES_DIR"; fi
}

# The repo URL is prompted: it names the owner.
setup_private_dotfiles() {
  [[ -n "$DOTFILES_DIR" ]] || return 0
  if [[ ! -d "$DOTFILES_DIR/.git" ]]; then
    local url
    url="$(prompt_value "Private dotfiles repo URL (empty to skip):")"
    [[ -n "$url" ]] || { warn "skipped: private dotfiles"; return 0; }
    git clone "$url" "$DOTFILES_DIR" || { warn "could not clone the private dotfiles"; return 0; }
    if [[ -d "$DOTFILES_DIR/.git-crypt" ]]; then
      (cd "$DOTFILES_DIR" && git-crypt unlock) || warn "encrypted files are still locked; import the GPG key, then run git-crypt unlock in $DOTFILES_DIR"
    fi
  fi
  link_live_stow
  if [[ -e "$BOOTSTRAP_HOME/.config/systemd/user/dotfiles-sync.timer" ]]; then
    systemctl --user daemon-reload
    systemctl --user enable --now dotfiles-sync.timer || warn "could not enable dotfiles-sync.timer"
    # The timer counts from the last run, so it needs a first one.
    systemctl --user start dotfiles-sync.service || warn "dotfiles sync failed; see journalctl --user -u dotfiles-sync"
  fi
}

# Allowlisted capture for private profiles: no symlink discovery.
capture_stow_includes() {
  log "Saving allowlisted dotfiles"
  : > "$PROFILE_STOW/MANIFEST"
  local rel real
  for rel in "${STOW_INCLUDE[@]+"${STOW_INCLUDE[@]}"}"; do
    if [[ ! -e "$BOOTSTRAP_HOME/$rel" ]]; then
      warn "dotfile missing: $rel"
      continue
    fi
    real="$(readlink -f "$BOOTSTRAP_HOME/$rel")"
    record_stow_item "$BOOTSTRAP_HOME/$rel" "$real"
  done
  if has_extra editors; then
    backup_editors
  fi
  # Column 3 is informational; home paths carry the username.
  sed -i "s|$BOOTSTRAP_HOME/|~/|g" "$PROFILE_STOW/MANIFEST"
  sort -u "$PROFILE_STOW/MANIFEST" -o "$PROFILE_STOW/MANIFEST"
  materialize_stow_tree
}

# Stow packages must contain real files. Live conversion leaves home links
# pointing at this tree; copying those links back would make a clone unusable.
materialize_stow_tree() {
  local link real tmp
  [[ -d "$PROFILE_STOW" ]] || return 0
  while IFS= read -r -d '' link; do
    real="$(readlink -f "$link" 2>/dev/null || true)"
    if [[ -n "$real" && -f "$real" && "$real" != "$link" ]]; then
      tmp="$(mktemp)"
      cp -a "$real" "$tmp"
      rm -f "$link"
      mv "$tmp" "$link"
      continue
    fi
    warn "removing unresolved stow symlink: ${link#"$PROFILE_STOW"/} -> $(readlink "$link")"
    rm -f "$link"
  done < <(find "$PROFILE_STOW" -type l -print0)
}

stow_packages() {
  find "$PROFILE_STOW" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort
}

apply_stow_package() {
  local pkg="$1"
  local live="${2:-0}"
  need_cmd stow
  [[ -d "$PROFILE_STOW/$pkg" ]] || return 0
  if [[ "$live" == "1" ]]; then
    adopt_live_targets "$pkg"
  fi
  stow -d "$PROFILE_STOW" -t "$BOOTSTRAP_HOME" --ignore='\.bootstrap-bak$' -R "$pkg"
}

apply_stow() {
  local live="${1:-0}"
  if sanitize_enabled; then
    if ! layer_selected base; then
      link_live_stow
      return 0
    fi
    # Live files stay outside git: private lines added later must not land here.
    log "Copying stripped dotfiles into $LIVE_STOW"
    install -d -m 700 "$LIVE_STOW"
    # An existing live file is the full version; never replace it with a stripped one.
    rsync -a --exclude MANIFEST --ignore-existing "$PROFILE_STOW"/ "$LIVE_STOW"/
    link_live_stow
    return 0
  fi
  need_cmd stow
  log "Applying stow packages into $BOOTSTRAP_HOME"
  local pkg
  while IFS= read -r pkg; do
    [[ -n "$pkg" ]] || continue
    apply_stow_package "$pkg" "$live"
  done < <(stow_packages)
}

same_dir_internal_link() {
  local live="$1"
  [[ -L "$live" ]] || return 1
  local real
  real="$(readlink -f "$live" 2>/dev/null || true)"
  [[ -n "$real" ]] || return 1
  [[ "$(dirname "$live")" == "$(dirname "$real")" ]]
}

adopt_live_targets() {
  local pkg="$1"
  local src rel live
  while IFS= read -r -d '' src; do
    rel="${src#"$PROFILE_STOW/$pkg"/}"
    [[ "$rel" == *.bootstrap-bak ]] && continue
    live="$BOOTSTRAP_HOME/$rel"
    # Leave theme-internal and systemd-wants links alone.
    if same_dir_internal_link "$live"; then
      continue
    fi
    case "$live" in
      "$BOOTSTRAP_HOME/.config/systemd/"*) continue ;;
    esac
    mkdir -p "$(dirname "$live")"
    if [[ -L "$live" ]]; then
      rm -f "$live"
    elif [[ -e "$live" ]]; then
      # Keep a one-time backup, then let stow own the path.
      if [[ ! -e "$live.bootstrap-bak" ]]; then
        mv "$live" "$live.bootstrap-bak"
      else
        rm -rf "$live"
      fi
    fi
  done < <(find "$PROFILE_STOW/$pkg" \( -type f -o -type l \) -print0)
}

convert_live_stow() {
  have stow || die "stow is required for live conversion (pacman -S stow)"
  scan_symlinks
  apply_stow 1
  log "Live home paths now point at $PROFILE_STOW"
}
