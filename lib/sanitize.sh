#!/usr/bin/env bash
# Private profiles: capture to a local stage, strip, check, then publish.
# Secrets are never stored; install prompts for them.

sanitizer() {
  python3 "$BOOTSTRAP_LIB/sanitize.py" --terms "$PRIVATE_TERMS" "$@"
}

private_failure() {
  notify_desktop "Backup blocked" "$1" || true
  die "$1"
}

# Point the capture paths at .local so raw files never touch the git tree.
begin_private_stage() {
  sanitize_enabled || return 0
  need_cmd python3
  [[ -f "$PRIVATE_TERMS" ]] || private_failure "missing private term list: $PRIVATE_TERMS"
  rm -rf "$STAGE_DIR"
  (umask 077 && mkdir -p "$STAGE_DIR"/{data,stow,os,kde,packages})
  # Package decisions are edited in the repo; carry them into the stage.
  rsync -a "$PROFILE_DIR/packages"/ "$STAGE_DIR/packages"/
  PROFILE_DATA="$STAGE_DIR/data"
  PROFILE_STOW="$STAGE_DIR/stow"
  PROFILE_OS="$STAGE_DIR/os"
  PROFILE_KDE="$STAGE_DIR/kde"
  PROFILE_PKGS="$STAGE_DIR/packages"
}

# Usage: publish_private_stage <section>...
publish_private_stage() {
  sanitize_enabled || return 0

  log "Stripping private data"
  rm -rf "$WITHHELD_DIR"
  (umask 077 && mkdir -p "$WITHHELD_DIR")
  sanitizer strip "$STAGE_DIR" "$WITHHELD_DIR" || private_failure "could not strip private data"
  sanitizer check "$STAGE_DIR" || private_failure "private data left in the staged backup"

  local section
  for section in "$@"; do
    mkdir -p "$PROFILE_DIR/$section"
    rsync -rlptD --delete "$STAGE_DIR/$section"/ "$PROFILE_DIR/$section"/
  done
  rm -rf "$STAGE_DIR"
  PROFILE_DATA="$PROFILE_DIR/data"
  PROFILE_STOW="$PROFILE_DIR/stow"
  PROFILE_OS="$PROFILE_DIR/os"
  PROFILE_KDE="$PROFILE_DIR/kde"
  PROFILE_PKGS="$PROFILE_DIR/packages"
}

# Everything git would commit, except the other profiles.
assert_no_private_data() {
  log "Checking the git tree for private data"
  local other
  local skip=()
  for other in "$BOOTSTRAP_ROOT"/profiles/*/; do
    other="$(basename "$other")"
    [[ "$other" == "$PROFILE" ]] || skip+=(--skip "profiles/$other/")
  done
  sanitizer check "$BOOTSTRAP_ROOT" --git "${skip[@]}" \
    || private_failure "refusing to continue: private data in the git tree"
}

# Without this, commands lacking --profile would fall back to home.
remember_private_host() {
  sanitize_enabled || return 0
  local map="$BOOTSTRAP_ROOT/.local/machines.conf"
  mkdir -p "$BOOTSTRAP_ROOT/.local"
  grep -qsx "$BOOTSTRAP_HOST  $PROFILE" "$map" || printf '%s  %s\n' "$BOOTSTRAP_HOST" "$PROFILE" >> "$map"
}

assert_private_identity() {
  local ident
  ident="$(git -C "$BOOTSTRAP_ROOT" var GIT_AUTHOR_IDENT) $(git -C "$BOOTSTRAP_ROOT" var GIT_COMMITTER_IDENT)"
  sanitizer text "$ident" || private_failure "commit identity contains private data"
}

# Usage: prompt_private_file <label> <dest> <mode>
prompt_private_file() {
  local label="$1" dest="$2" mode="$3"
  local choice src tmp
  if [[ -s "$dest" ]] && ! confirm "$label: $dest exists. Replace it?"; then
    return 0
  fi
  choice="$(prompt_value "$label: [p]aste, [f]ile path or [s]kip?" s)"
  case "$choice" in
    p|P)
      tmp="$(mktemp)"
      printf 'Paste now (hidden). Press Enter, then Ctrl-D, to finish.\n'
      stty -echo
      cat > "$tmp" || true
      stty echo
      ;;
    f|F)
      src="$(prompt_value "Path:")"
      src="${src/#\~/$BOOTSTRAP_HOME}"
      [[ -f "$src" ]] || { warn "no such file: $src"; return 0; }
      tmp="$(mktemp)"
      cat "$src" > "$tmp"
      ;;
    *)
      warn "skipped: $label"
      return 0
      ;;
  esac
  if [[ ! -s "$tmp" ]]; then
    rm -f "$tmp"
    warn "nothing entered: $label"
    return 0
  fi
  [[ -d "$(dirname "$dest")" ]] || install -d -m 700 "$(dirname "$dest")"
  install -m "$mode" "$tmp" "$dest"
  rm -f "$tmp"
  log "Wrote $dest"
}

prompt_private_ssh_keys() {
  local dir="$BOOTSTRAP_HOME/.ssh"
  local name
  install -d -m 700 "$dir"
  if [[ ! -f "$dir/id_ed25519" ]] && confirm "Generate a new SSH key? (No = import one)"; then
    # Ask in the terminal: a failing GUI askpass silently means no passphrase.
    SSH_ASKPASS_REQUIRE=never ssh-keygen -t ed25519 -f "$dir/id_ed25519" -C "$BOOTSTRAP_USER@$BOOTSTRAP_HOST" || warn "no SSH key generated"
  fi
  while confirm "Import an SSH private key?"; do
    name="$(prompt_value "Key file name:" id_ed25519)"
    name="$(basename "$name")"
    prompt_private_file "SSH key $name" "$dir/$name" 600
    if [[ -f "$dir/$name" ]]; then
      SSH_ASKPASS_REQUIRE=never ssh-keygen -y -f "$dir/$name" > "$dir/$name.pub" || { rm -f "$dir/$name.pub"; warn "$name is not a usable key"; }
    fi
  done
}

offer_logins() {
  local entry label arg
  for entry in "$@"; do
    IFS='|' read -r label arg <<< "$entry"
    if have "${arg%% *}" && confirm "Sign in to $label now?"; then
      $arg || warn "sign-in failed: $label"
    fi
  done
}

prompt_profile_secrets() {
  if [[ ! -t 0 ]]; then
    warn "no terminal; secrets were not prompted"
    return 0
  fi
  log "Secrets are not stored anywhere. Enter them now, or skip and rerun: ./bootstrap secrets --profile $PROFILE"
  local name email entry kind label dest arg value
  local prompts=()
  if layer_selected base; then
    prompts+=("${SECRET_PROMPTS[@]}")
    name="$(prompt_value "Git user name:" "$(git config --global user.name || true)")"
    email="$(prompt_value "Git email:" "$(git config --global user.email || true)")"
    [[ -z "$name" ]] || git config --global user.name "$name"
    [[ -z "$email" ]] || git config --global user.email "$email"
    prompt_private_ssh_keys
  fi
  if layer_selected company; then
    prompts+=("${COMPANY_SECRET_PROMPTS[@]}")
  fi

  for entry in "${prompts[@]}"; do
    IFS='|' read -r kind label dest arg <<< "$entry"
    case "$kind" in
      file) prompt_private_file "$label" "$dest" "$arg" ;;
      value)
        if [[ -s "$dest" ]] && ! confirm "$label: $dest exists. Replace it?"; then
          continue
        fi
        value="$(prompt_secret "$label (hidden, empty to skip):")"
        [[ -n "$value" ]] || continue
        (umask 077 && printf '%s=%q\n' "$arg" "$value" > "$dest")
        chmod 600 "$dest"
        log "Wrote $dest"
        ;;
      *) warn "unknown secret prompt: $kind" ;;
    esac
  done

  if layer_selected base && have gpg && confirm "Import a GPG private key?"; then
    value="$(prompt_value "Path to the exported key:")"
    gpg --import "${value/#\~/$BOOTSTRAP_HOME}" || warn "GPG import failed"
  fi

  # Order matters: GitHub access, then the repo, then sign-ins that read its configs.
  if layer_selected base; then offer_logins "${LOGIN_COMMANDS[@]}"; fi
  if layer_selected company; then
    setup_private_dotfiles
    offer_logins "${COMPANY_LOGIN_COMMANDS[@]}"
  fi
}
