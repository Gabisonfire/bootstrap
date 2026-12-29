#!/usr/bin/env bash
# Shared helpers for bootstrap backup/install.

BOOTSTRAP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOOTSTRAP_LIB="$BOOTSTRAP_ROOT/lib"
BOOTSTRAP_USER="${SUDO_USER:-$USER}"
BOOTSTRAP_HOME="$(getent passwd "$BOOTSTRAP_USER" | cut -d: -f6)"
BOOTSTRAP_HOST="$(hostname -s 2>/dev/null || hostname)"

log()  { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }

notify_desktop() {
  local title="$1"
  local body="$2"
  local bus="/run/user/$(id -u)/bus"
  if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$bus" ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$bus"
  fi
  if have notify-send; then
    notify-send --app-name="Bootstrap" --urgency=normal "$title" "$body" \
      || warn "desktop notification failed"
  else
    warn "notify-send is missing; $title: $body"
  fi
}

need_cmd() {
  have "$1" || die "missing command: $1"
}

confirm() {
  local prompt="$1"
  local reply
  if [[ ! -t 0 ]]; then
    return 1
  fi
  read -r -p "$prompt [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]]
}

prompt_value() {
  local prompt="$1"
  local default="${2:-}"
  local reply
  if [[ -n "$default" ]]; then
    read -r -p "$prompt [$default] " reply
    printf '%s\n' "${reply:-$default}"
  else
    read -r -p "$prompt " reply
    printf '%s\n' "$reply"
  fi
}

prompt_secret() {
  local prompt="$1"
  local reply
  read -r -s -p "$prompt " reply
  printf '\n' >&2
  printf '%s\n' "$reply"
}

resolve_profile() {
  local requested="${1:-}"
  if [[ -n "$requested" ]]; then
    printf '%s\n' "$requested"
    return
  fi
  # The local file maps hosts whose names must stay out of git.
  local map host profile
  for map in "$BOOTSTRAP_ROOT/.local/machines.conf" "$BOOTSTRAP_ROOT/machines.conf"; do
    [[ -f "$map" ]] || continue
    while read -r host profile; do
      [[ -z "$host" || "$host" =~ ^# ]] && continue
      if [[ "$host" == "$BOOTSTRAP_HOST" ]]; then
        printf '%s\n' "$profile"
        return
      fi
    done < "$map"
  done
  printf 'home\n'
}

load_profile() {
  PROFILE="$(resolve_profile "${1:-}")"
  PROFILE_DIR="$BOOTSTRAP_ROOT/profiles/$PROFILE"
  PROFILE_CONF="$PROFILE_DIR/profile.conf"
  [[ -f "$PROFILE_CONF" ]] || die "unknown profile '$PROFILE' (missing $PROFILE_CONF)"

  FOLDERS=()
  EXTRAS=()
  STOW_SKIP_PREFIXES=()
  LOCAL_BIN_INCLUDE=()
  GIT_REMOTE=""
  GIT_BRANCH="master"
  COLD_ROOT="/mnt/cold/backups"
  USE_COLD=1
  KEEP_ARCHIVES=14
  # Private profiles: strip identifiers, keep no secret snapshots, prompt instead.
  SANITIZE=0
  RESTORE_SYSTEM=0
  FILE_MANAGER=thunar
  STOW_INCLUDE=()
  SECRET_PROMPTS=()
  LOGIN_COMMANDS=()
  LAYERS=()
  COMPANY_EXTENSIONS=()
  COMPANY_SERVICES=()
  DOTFILES_DIR=""
  COMPANY_SECRET_PROMPTS=()
  COMPANY_LOGIN_COMMANDS=()
  GIT_COMMIT_NAME=""
  GIT_COMMIT_EMAIL=""

  # profile.conf uses $HOME; keep it bound to the real user home.
  HOME="$BOOTSTRAP_HOME"
  # Live dotfiles of private profiles. Outside every git repo on purpose.
  LIVE_STOW="$BOOTSTRAP_HOME/.local/share/bootstrap/stow/$PROFILE"
  # shellcheck disable=SC1090
  source "$PROFILE_CONF"

  PROFILE_DATA="$PROFILE_DIR/data"
  PROFILE_STOW="$PROFILE_DIR/stow"
  PROFILE_OS="$PROFILE_DIR/os"
  PROFILE_KDE="$PROFILE_DIR/kde"
  PROFILE_PKGS="$PROFILE_DIR/packages"
  DROP_BACKUP="${DROP_BACKUP:-$BOOTSTRAP_HOME/Documents/_backup}"
  DROP_ARCHIVES="$BOOTSTRAP_ROOT/.local/drop-archives"
  SECRETS_DIR="$BOOTSTRAP_ROOT/.local/secrets/$PROFILE"
  BULK_DIR="$BOOTSTRAP_ROOT/.local/bulk/$PROFILE"
  BULK_ARCHIVES="$BOOTSTRAP_ROOT/.local/bulk-archives/$PROFILE"
  PRIVATE_TERMS="$BOOTSTRAP_ROOT/.local/sanitize/$PROFILE.terms"
  WITHHELD_DIR="$BOOTSTRAP_ROOT/.local/withheld/$PROFILE"
  STAGE_DIR="$BOOTSTRAP_ROOT/.local/stage/$PROFILE"
  LAYER_STATE="$BOOTSTRAP_ROOT/.local/layers/$PROFILE"
  check_layer
}

sanitize_enabled() {
  [[ "${SANITIZE:-0}" == "1" ]]
}

cold_enabled() {
  [[ "${USE_COLD:-1}" == "1" ]]
}

cold_mounted() {
  cold_enabled || return 1
  [[ -d "${COLD_ROOT:-}" ]]
}

storage_available() {
  # Local bulk/secrets snapshots or mounted cold storage.
  [[ -d "${BULK_DIR:-}/secrets" || -d "${SECRETS_DIR:-}/ssh" ]] && return 0
  cold_mounted || return 1
  [[ -d "$COLD_ROOT/$BOOTSTRAP_HOST/$PROFILE/bulk/archives" || -d "$COLD_ROOT/$BOOTSTRAP_HOST/$PROFILE/secrets" ]]
}

has_extra() {
  local want="$1"
  local item
  for item in "${EXTRAS[@]+"${EXTRAS[@]}"}"; do
    [[ "$item" == "$want" ]] && return 0
  done
  return 1
}

ensure_dirs() {
  mkdir -p \
    "$PROFILE_DATA" \
    "$PROFILE_STOW" \
    "$PROFILE_OS" \
    "$PROFILE_KDE" \
    "$PROFILE_PKGS"
  sanitize_enabled && return 0
  mkdir -p \
    "$DROP_BACKUP" \
    "$DROP_ARCHIVES" \
    "$SECRETS_DIR" \
    "$BULK_DIR" \
    "$BULK_ARCHIVES"
}

is_owned_git_repo() {
  local path="$1"
  [[ -d "$path" ]] || return 1
  [[ -e "$path/.git" ]] || return 1
  local owner
  owner="$(stat -c '%U' "$path" 2>/dev/null || true)"
  [[ "$owner" == "$BOOTSTRAP_USER" ]]
}

git_remote_url() {
  local path="$1"
  git -C "$path" remote get-url origin 2>/dev/null \
    || git -C "$path" remote get-url "$(git -C "$path" remote | head -n1)" 2>/dev/null \
    || true
}

path_is_skipped() {
  local path="$1"
  local prefix
  for prefix in "${STOW_SKIP_PREFIXES[@]+"${STOW_SKIP_PREFIXES[@]}"}"; do
    [[ "$path" == "$prefix" || "$path" == "$prefix"/* ]] && return 0
  done
  return 1
}

copy_file() {
  local src="$1"
  local dest="$2"
  [[ -e "$src" || -L "$src" ]] || return 0
  mkdir -p "$(dirname "$dest")"
  cp -a --no-preserve=ownership "$src" "$dest" 2>/dev/null || cp -a "$src" "$dest"
}

copy_tree() {
  local src="$1"
  local dest="$2"
  [[ -e "$src" ]] || return 0
  mkdir -p "$dest"
  rsync -rltD --delete --no-owner --no-group "$src"/ "$dest"/
}

require_user() {
  [[ "$(id -u)" -ne 0 ]] || die "run this as $BOOTSTRAP_USER, not root"
}

sudo_cmd() {
  if [[ "$(id -u)" -eq 0 ]]; then
    "$@"
  else
    sudo "$@"
  fi
}
