#!/usr/bin/env bash
# Secret detection, stripping, and install-time prompts.

# Split the literals so this file does not match its own scan.
SECRET_CONTENT_REGEX="BEGIN (OPENSSH|RSA|EC|DSA) PRIVATE"' KEY|BEGIN PRIVATE'" KEY|aws_secret_access_key[[:space:]]*="
SECRET_NAME_REGEX='^(id_(rsa|ed25519|ecdsa|dsa)|\.secure|credentials(\..*)?|\.env(\..*)?|.+\.(pem|p12|pfx|key))$'

is_secret_path() {
  local path="$1"
  local base
  base="$(basename "$path")"
  case "$base" in
    id_rsa|id_ed25519|id_ecdsa|id_dsa|.secure|credentials|credentials.json|.env)
      return 0
      ;;
    *.pub)
      return 1
      ;;
  esac
  [[ "$base" =~ $SECRET_NAME_REGEX ]]
}

scan_tree_for_secrets() {
  local root="$1"
  local found=0
  local file
  [[ -d "$root" ]] || return 0
  while IFS= read -r -d '' file; do
    if is_secret_path "$file"; then
      warn "secret path: $file"
      found=1
    fi
  done < <(find "$root" -type f -print0 2>/dev/null)
  while IFS= read -r file; do
    [[ -n "$file" ]] || continue
    warn "secret content: $file"
    found=1
  done < <(grep -RIl -E "$SECRET_CONTENT_REGEX" "$root" 2>/dev/null || true)
  return "$found"
}

assert_git_tree_clean() {
  log "Scanning git tree for credentials"
  local failed=0
  local root
  for root in \
    "$BOOTSTRAP_ROOT/profiles" \
    "$BOOTSTRAP_ROOT/lib" \
    "$BOOTSTRAP_ROOT/systemd"
  do
    if ! scan_tree_for_secrets "$root"; then
      failed=1
    fi
  done
  [[ "$failed" -eq 0 ]] || die "refusing to commit: credentials found in the git tree"
}

write_cifs_credentials() {
  local dest="$BOOTSTRAP_HOME/.secure"
  local username password domain
  log "CIFS mounts need $dest"
  if [[ -f "$dest" ]] && ! confirm "Replace existing $dest?"; then
    return 0
  fi
  username="$(prompt_value "CIFS username")"
  password="$(prompt_secret "CIFS password:")"
  domain="$(prompt_value "CIFS domain (optional)" "")"
  umask 077
  {
    printf 'username=%s\n' "$username"
    printf 'password=%s\n' "$password"
    [[ -n "$domain" ]] && printf 'domain=%s\n' "$domain"
  } > "$dest"
  chmod 600 "$dest"
  log "Wrote $dest"
}

secrets_snapshot_dir() {
  if [[ -d "$SECRETS_DIR/ssh" || -f "$SECRETS_DIR/secure" ]]; then
    printf '%s\n' "$SECRETS_DIR"
    return 0
  fi
  if cold_mounted && [[ -d "$COLD_ROOT/$BOOTSTRAP_HOST/$PROFILE/secrets" ]]; then
    printf '%s\n' "$COLD_ROOT/$BOOTSTRAP_HOST/$PROFILE/secrets"
    return 0
  fi
  return 1
}

restore_ssh_keys_from_storage() {
  local src="$1"
  local ssh_dir="$BOOTSTRAP_HOME/.ssh"
  [[ -d "$src/ssh" ]] || return 1
  mkdir -p "$ssh_dir"
  chmod 700 "$ssh_dir"
  rsync -a "$src/ssh"/ "$ssh_dir"/
  chmod 700 "$ssh_dir"
  find "$ssh_dir" -type f -name '*.pub' -exec chmod 644 {} \;
  find "$ssh_dir" -type f ! -name '*.pub' ! -name 'config' ! -name 'known_hosts*' -exec chmod 600 {} \;
  log "Restored SSH material from storage"
}

prompt_ssh_keys() {
  local ssh_dir="$BOOTSTRAP_HOME/.ssh"
  mkdir -p "$ssh_dir"
  chmod 700 "$ssh_dir"
  log "No secret storage available; prompting for SSH keys"
  if confirm "Generate a new ed25519 SSH key?"; then
    local key="$ssh_dir/id_ed25519"
    if [[ -f "$key" ]] && ! confirm "$key exists; overwrite?"; then
      :
    else
      ssh-keygen -t ed25519 -f "$key" -N "" -C "$BOOTSTRAP_USER@$BOOTSTRAP_HOST"
    fi
  else
    warn "SSH private keys were not restored."
  fi
  if [[ ! -f "$ssh_dir/aur" ]]; then
    warn "If needed, copy the AUR private key to $ssh_dir/aur and chmod 600 it."
  fi
}

restore_or_prompt_secrets() {
  local src=""
  if src="$(secrets_snapshot_dir)"; then
    log "Restoring secrets from $src"
    restore_ssh_keys_from_storage "$src" || prompt_ssh_keys
    if has_extra kube_aws; then
      [[ -d "$src/kube" ]] && copy_tree "$src/kube" "$BOOTSTRAP_HOME/.kube"
      [[ -d "$src/aws" ]] && copy_tree "$src/aws" "$BOOTSTRAP_HOME/.aws"
      [[ -d "$src/gnupg" ]] && copy_tree "$src/gnupg" "$BOOTSTRAP_HOME/.gnupg"
      chmod 700 "$BOOTSTRAP_HOME/.gnupg" 2>/dev/null || true
    fi
    return 0
  fi

  prompt_ssh_keys
  if has_extra kube_aws; then
    warn "kube/aws/gnupg storage is unavailable. Restore those directories manually if needed."
  fi
}
