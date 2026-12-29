#!/usr/bin/env bash
# Optional layers inside one profile. LAYERS=(base company) in profile.conf;
# everything not listed as company belongs to base.

layered() {
  [[ "${#LAYERS[@]}" -gt 0 ]]
}

# No --layer means every layer.
layer_selected() {
  [[ -z "${LAYER:-}" || "$LAYER" == "$1" ]]
}

in_list() {
  local want="$1" item
  shift
  for item in "$@"; do
    [[ "$item" == "$want" ]] && return 0
  done
  return 1
}

check_layer() {
  [[ -n "${LAYER:-}" ]] || return 0
  layered || die "profile $PROFILE has no layers"
  in_list "$LAYER" "${LAYERS[@]}" || die "unknown layer '$LAYER' (use: ${LAYERS[*]})"
}

# Usage: item_selected <item> <company items...>
item_selected() {
  if in_list "$@"; then layer_selected company; else layer_selected base; fi
}

# Which layers this machine has. Backup must not erase the lists of a layer
# that was never installed here.
layer_present() {
  layered || return 0
  [[ -f "$LAYER_STATE" ]] || return 0
  grep -qx "$1" "$LAYER_STATE"
}

mark_layers() {
  layered || return 0
  local layer
  mkdir -p "$(dirname "$LAYER_STATE")"
  touch "$LAYER_STATE"
  for layer in "${LAYERS[@]}"; do
    layer_selected "$layer" || continue
    grep -qx "$layer" "$LAYER_STATE" || printf '%s\n' "$layer" >> "$LAYER_STATE"
  done
}

# Usage: keep_absent_company <new file> <saved file> <company items...>
keep_absent_company() {
  local new="$1" saved="$2" item
  shift 2
  layer_present company && return 0
  [[ -f "$saved" ]] || return 0
  for item in "$@"; do
    grep -qxF "$item" "$saved" || continue
    grep -qxF "$item" "$new" 2>/dev/null || printf '%s\n' "$item" >> "$new"
  done
}
