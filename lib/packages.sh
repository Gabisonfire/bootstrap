#!/usr/bin/env bash
# Pacman / yay package lists, review, and install.

PACKAGE_REVIEW_FILE=""
PACKAGE_BLACKLIST=""
PACKAGE_WHITELIST=""
PACKAGE_COMPANY=""
NEEDED_NATIVE=""
NEEDED_AUR=""

init_package_paths() {
  PACKAGE_REVIEW_FILE="$PROFILE_PKGS/review.tsv"
  PACKAGE_BLACKLIST="$PROFILE_PKGS/blacklist.txt"
  PACKAGE_WHITELIST="$PROFILE_PKGS/whitelist.txt"
  PACKAGE_COMPANY="$PROFILE_PKGS/company.txt"
  NEEDED_NATIVE="$PROFILE_PKGS/needed-native.txt"
  NEEDED_AUR="$PROFILE_PKGS/needed-aur.txt"
}

refresh_package_inventory() {
  need_cmd pacman
  init_package_paths
  log "Saving package inventory"
  mkdir -p "$PROFILE_PKGS"
  LC_ALL=C pacman -Qqen > "$PROFILE_PKGS/pacman-native.txt"
  LC_ALL=C pacman -Qqem > "$PROFILE_PKGS/pacman-foreign.txt"
  if have yay; then
    yay -Qqem > "$PROFILE_PKGS/yay-foreign.txt" 2>/dev/null || cp "$PROFILE_PKGS/pacman-foreign.txt" "$PROFILE_PKGS/yay-foreign.txt"
  else
    cp "$PROFILE_PKGS/pacman-foreign.txt" "$PROFILE_PKGS/yay-foreign.txt"
  fi
  LC_ALL=C pacman -Qqe > "$PROFILE_PKGS/explicit.txt"
  log "Native packages: $(wc -l < "$PROFILE_PKGS/pacman-native.txt")"
  log "Foreign/AUR packages: $(wc -l < "$PROFILE_PKGS/pacman-foreign.txt")"
}

list_review_packages() {
  init_package_paths
  [[ -f "$PACKAGE_REVIEW_FILE" ]] || return 0
  awk -F'\t' 'NR>1 && $1 != "" { print $1 }' "$PACKAGE_REVIEW_FILE"
}

notify_new_review_packages() {
  local added="$1"
  local count preview extra body
  init_package_paths
  local review="$PROFILE_DIR/packages/review.tsv"
  count="$(printf '%s\n' "$added" | grep -cve '^$' || true)"
  [[ "$count" -gt 0 ]] || return 0
  preview="$(printf '%s\n' "$added" | awk 'NF { names[++n]=$0 } END {
    limit = (n < 5 ? n : 5)
    for (i = 1; i <= limit; i++) {
      printf "%s%s", names[i], (i < limit ? ", " : "")
    }
  }')"
  extra=""
  if [[ "$count" -gt 5 ]]; then
    extra=" and $((count - 5)) more"
  fi
  if [[ "$count" -eq 1 ]]; then
    body="Backup added 1 package to review: ${preview}${extra}. Edit $review"
  else
    body="Backup added ${count} packages to review: ${preview}${extra}. Edit $review"
  fi
  log "$body"
  sanitize_enabled || notify_desktop "Package review" "$body"
}

backup_packages() {
  local before after added
  init_package_paths
  before="$(mktemp)"
  after="$(mktemp)"
  list_review_packages > "$before"
  refresh_package_inventory
  write_package_report
  apply_package_review
  list_review_packages > "$after"
  added="$(LC_ALL=C comm -13 <(LC_ALL=C sort -u "$before") <(LC_ALL=C sort -u "$after") || true)"
  rm -f "$before" "$after"
  if [[ -n "$added" ]]; then
    notify_new_review_packages "$added"
  fi
}

decision_is_drop() {
  local decision="${1,,}"
  decision="${decision//[[:space:]]/}"
  case "$decision" in
    no|n|drop) return 0 ;;
    *) return 1 ;;
  esac
}

decision_is_keep() {
  local decision="${1,,}"
  decision="${decision//[[:space:]]/}"
  case "$decision" in
    ""|yes|y|keep|c|company) return 0 ;;
    *) return 1 ;;
  esac
}

pkg_in_list() {
  local pkg="$1"
  local list="$2"
  [[ -f "$list" ]] || return 1
  grep -qx "$pkg" "$list"
}

pkg_is_blacklisted() {
  pkg_in_list "$1" "$PACKAGE_BLACKLIST"
}

pkg_is_whitelisted() {
  pkg_in_list "$1" "$PACKAGE_WHITELIST"
}

pkg_is_aur() {
  local pkg="$1"
  if [[ -f "$PROFILE_PKGS/yay-foreign.txt" ]] && grep -qx "$pkg" "$PROFILE_PKGS/yay-foreign.txt"; then
    return 0
  fi
  if [[ -f "$PROFILE_PKGS/pacman-foreign.txt" ]] && grep -qx "$pkg" "$PROFILE_PKGS/pacman-foreign.txt"; then
    return 0
  fi
  LC_ALL=C pacman -Qmq "$pkg" >/dev/null 2>&1
}

update_package_lists() {
  need_cmd python3
  init_package_paths
  mkdir -p "$PROFILE_PKGS"
  python3 - "$PACKAGE_REVIEW_FILE" "$PACKAGE_WHITELIST" "$PACKAGE_BLACKLIST" "$PACKAGE_COMPANY" <<'PY'
import csv
import sys
from pathlib import Path

review_path, whitelist_path, blacklist_path, company_path = map(Path, sys.argv[1:])
keep = {"yes", "y", "keep"}
keep_company = {"c", "company"}
drop = {"no", "n", "drop"}

def load_list(path: Path) -> set[str]:
    if not path.is_file():
        return set()
    return {line.strip() for line in path.read_text().splitlines() if line.strip()}

whitelist = load_list(whitelist_path)
blacklist = load_list(blacklist_path)
company = load_list(company_path)

if review_path.is_file():
    with review_path.open(newline="") as fh:
        reader = csv.DictReader(fh, delimiter="\t")
        for row in reader:
            name = (row.get("name") or "").strip()
            decision = (row.get("decision") or "").strip().lower()
            if not name:
                continue
            layer = (row.get("layer") or "").strip().lower()
            if layer in ("c", "company"):
                company.add(name)
            elif layer in ("b", "base"):
                company.discard(name)
            elif layer:
                print(f"warning: unknown layer '{layer}' for {name}; unchanged", file=sys.stderr)
            if decision in keep:
                whitelist.add(name)
                blacklist.discard(name)
            elif decision in keep_company:
                whitelist.add(name)
                blacklist.discard(name)
                company.add(name)
            elif decision in drop:
                blacklist.add(name)
                whitelist.discard(name)

whitelist_path.write_text("".join(f"{name}\n" for name in sorted(whitelist)))
blacklist_path.write_text("".join(f"{name}\n" for name in sorted(blacklist)))
if company or company_path.is_file():
    company_path.write_text("".join(f"{name}\n" for name in sorted(company)))
PY
  chmod 644 "$PACKAGE_WHITELIST" "$PACKAGE_BLACKLIST"
}

DESKTOP_PKGS=""

load_desktop_packages() {
  DESKTOP_PKGS="$(mktemp)"
  pacman -Qoq /usr/share/applications/*.desktop 2>/dev/null | sort -u > "$DESKTOP_PKGS" || true
}

pkg_has_desktop() {
  local pkg="$1"
  [[ -n "$DESKTOP_PKGS" && -f "$DESKTOP_PKGS" ]] || return 1
  grep -qx "$pkg" "$DESKTOP_PKGS"
}

review_column() {
  local header="$1"
  local name="$2"
  awk -F'\t' -v n="$name" '{
    for (i = 1; i <= NF; i++) if ($i == n) { print i; exit }
  }' <<< "$header"
}

load_history_hits() {
  local out="$1"
  # Shell history names hosts, repos and clusters; private profiles never read it.
  if sanitize_enabled; then
    : > "$out"
    return 0
  fi
  python3 "$BOOTSTRAP_LIB/pkghistory.py" "$PROFILE_PKGS/explicit.txt" "$BOOTSTRAP_HOME" > "$out"
}

suggest_package() {
  local pkg="$1"
  case "$pkg" in
    *-debug|*-docs)
      printf 'drop\n'
      return
      ;;
    xfce4*|xfce*|lightdm*|lxdm|blueberry|eos-*|endeavouros-*|welcome|mousepad)
      printf 'drop\n'
      return
      ;;
    base|base-devel|linux|linux-firmware|plasma-meta|plasma-desktop|plasma-workspace|sddm|networkmanager|sudo|git|stow|yay|openssh|rsync|zstd)
      printf 'keep\n'
      return
      ;;
  esac
  if pkg_has_desktop "$pkg" || [[ "${PKG_HISTORY[$pkg]:-no}" == "yes" ]]; then
    printf 'keep\n'
  else
    printf 'review\n'
  fi
}

write_package_report() {
  need_cmd pacman
  need_cmd python3
  init_package_paths
  mkdir -p "$PROFILE_PKGS"
  if [[ ! -f "$PROFILE_PKGS/explicit.txt" ]]; then
    LC_ALL=C pacman -Qqe > "$PROFILE_PKGS/explicit.txt"
  fi

  local existing="$PACKAGE_REVIEW_FILE"
  local tmp info foreign history_hits
  tmp="$(mktemp)"
  info="$(mktemp)"
  foreign="$(mktemp)"
  history_hits="$(mktemp)"
  update_package_lists
  load_desktop_packages
  load_history_hits "$history_hits"

  LC_ALL=C pacman -Qei > "$info"
  LC_ALL=C pacman -Qmq > "$foreign" 2>/dev/null || true

  declare -A PKG_DESC=()
  declare -A PKG_DATE=()
  declare -A PKG_ORIGIN=()
  declare -A PKG_DECISION=()
  declare -A PKG_HISTORY=()
  declare -A PKG_HISTORY_CMD=()

  local name="" desc="" date=""
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ -z "$line" ]]; then
      if [[ -n "$name" ]]; then
        PKG_DESC["$name"]="$desc"
        PKG_DATE["$name"]="$date"
      fi
      name=""
      desc=""
      date=""
      continue
    fi
    case "$line" in
      Name*)
        name="${line#*: }"
        ;;
      Description*)
        desc="${line#*: }"
        desc="${desc//$'\t'/ }"
        ;;
      Install\ Date*)
        date="${line#*: }"
        ;;
    esac
  done < "$info"
  if [[ -n "$name" ]]; then
    PKG_DESC["$name"]="$desc"
    PKG_DATE["$name"]="$date"
  fi

  local pkg
  while IFS= read -r pkg; do
    [[ -n "$pkg" ]] || continue
    PKG_ORIGIN["$pkg"]="aur"
  done < "$foreign"

  local hpkg hfound hcmd
  while IFS=$'\t' read -r hpkg hfound hcmd; do
    [[ -n "$hpkg" ]] || continue
    PKG_HISTORY["$hpkg"]="$hfound"
    PKG_HISTORY_CMD["$hpkg"]="$hcmd"
  done < "$history_hits"

  if [[ -f "$existing" ]]; then
    local dname ddecision
    while IFS=$'\t' read -r dname ddecision; do
      [[ -n "$dname" ]] || continue
      PKG_DECISION["$dname"]="$ddecision"
    done < <(python3 - "$existing" <<'PY'
import csv
import sys

with open(sys.argv[1], newline="") as fh:
    reader = csv.DictReader(fh, delimiter="\t")
    for row in reader:
        name = (row.get("name") or "").strip()
        if not name:
            continue
        print(f"{name}\t{row.get('decision') or ''}")
PY
)
  fi

  printf 'name\torigin\tdescription\tinstall_date\tdesktop\thistory\thistory_cmd\tsuggest\tdecision' > "$tmp"
  if layered; then printf '\tlayer' >> "$tmp"; fi
  printf '\n' >> "$tmp"

  local origin desktop history history_cmd suggest decision layer
  while IFS= read -r pkg; do
    [[ -n "$pkg" ]] || continue
    pkg_is_blacklisted "$pkg" && continue
    pkg_is_whitelisted "$pkg" && continue
    origin="${PKG_ORIGIN[$pkg]:-native}"
    desc="${PKG_DESC[$pkg]:-}"
    date="${PKG_DATE[$pkg]:-}"
    if pkg_has_desktop "$pkg"; then desktop=yes; else desktop=no; fi
    history="${PKG_HISTORY[$pkg]:-no}"
    history_cmd="${PKG_HISTORY_CMD[$pkg]:-}"
    history_cmd="${history_cmd//$'\t'/ }"
    suggest="$(suggest_package "$pkg")"
    decision="${PKG_DECISION[$pkg]:-}"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
      "$pkg" "$origin" "$desc" "$date" "$desktop" "$history" "$history_cmd" "$suggest" "$decision" >> "$tmp"
    if layered; then
      if pkg_in_list "$pkg" "$PACKAGE_COMPANY"; then layer=company; else layer=base; fi
      printf '\t%s' "$layer" >> "$tmp"
    fi
    printf '\n' >> "$tmp"
  done < "$PROFILE_PKGS/explicit.txt"

  local sorted
  sorted="$(mktemp)"
  {
    IFS= read -r header < "$tmp"
    printf '%s\n' "$header"
    python3 - "$tmp" <<'PY'
import sys
from datetime import datetime
from pathlib import Path

formats = (
    "%a %b %d %H:%M:%S %Y",
    "%a %d %b %Y %I:%M:%S %p",
)

def parse_date(value: str) -> datetime:
    text = " ".join(value.split())
    for fmt in formats:
        try:
            return datetime.strptime(text, fmt)
        except ValueError:
            continue
    return datetime.min

rows = []
for line in Path(sys.argv[1]).read_text().splitlines()[1:]:
    cols = line.split("\t")
    date = cols[3] if len(cols) > 3 else ""
    rows.append((parse_date(date), cols[0] if cols else "", line))
rows.sort(key=lambda row: (row[0], row[1]), reverse=True)
for _, _, line in rows:
    print(line)
PY
  } > "$sorted"
  mv "$sorted" "$tmp"

  mv "$tmp" "$PACKAGE_REVIEW_FILE"
  chmod 644 "$PACKAGE_REVIEW_FILE"
  rm -f "$DESKTOP_PKGS" "$info" "$foreign" "$history_hits"
  unset PKG_DESC PKG_DATE PKG_ORIGIN PKG_DECISION PKG_HISTORY PKG_HISTORY_CMD
  log "Wrote $PACKAGE_REVIEW_FILE"
}

apply_package_review() {
  need_cmd python3
  init_package_paths
  [[ -f "$PACKAGE_REVIEW_FILE" ]] || die "missing $PACKAGE_REVIEW_FILE; run packages report first"
  update_package_lists

  local tmp_native tmp_aur
  tmp_native="$(mktemp)"
  tmp_aur="$(mktemp)"
  : > "$tmp_native"
  : > "$tmp_aur"

  local name origin decision
  local unknown=0
  if [[ -f "$PACKAGE_WHITELIST" ]]; then
    while IFS= read -r name; do
      [[ -n "$name" ]] || continue
      pkg_is_blacklisted "$name" && continue
      if pkg_is_aur "$name"; then
        printf '%s\n' "$name" >> "$tmp_aur"
      else
        printf '%s\n' "$name" >> "$tmp_native"
      fi
    done < "$PACKAGE_WHITELIST"
  fi

  while IFS=$'\t' read -r name origin decision; do
    [[ -n "$name" ]] || continue
    if pkg_is_blacklisted "$name" || pkg_is_whitelisted "$name" || decision_is_drop "$decision"; then
      continue
    fi
    if ! decision_is_keep "$decision"; then
      warn "unknown decision '$decision' for $name; keeping it"
      unknown=$((unknown + 1))
    fi
    if [[ "$origin" == "aur" ]]; then
      printf '%s\n' "$name" >> "$tmp_aur"
    else
      printf '%s\n' "$name" >> "$tmp_native"
    fi
  done < <(python3 - "$PACKAGE_REVIEW_FILE" <<'PY'
import csv
import sys

with open(sys.argv[1], newline="") as fh:
    reader = csv.DictReader(fh, delimiter="\t")
    for row in reader:
        name = (row.get("name") or "").strip()
        if not name:
            continue
        print(f"{name}\t{row.get('origin') or ''}\t{row.get('decision') or ''}")
PY
)

  if layered; then
    split_needed_lists "$tmp_native" "$tmp_aur"
    rm -f "$NEEDED_NATIVE" "$NEEDED_AUR"
  else
    sort -u "$tmp_native" > "$NEEDED_NATIVE"
    sort -u "$tmp_aur" > "$NEEDED_AUR"
    log "Needed native: $(wc -l < "$NEEDED_NATIVE")"
    log "Needed AUR: $(wc -l < "$NEEDED_AUR")"
  fi
  rm -f "$tmp_native" "$tmp_aur"
  if [[ "$unknown" -gt 0 ]]; then
    warn "$unknown packages had an unrecognized decision; accepted values: yes, y, keep, c, company, no, n, drop, or blank"
  fi
}

# Write packages/<layer>/needed-*.txt. A layer absent here keeps its saved lists.
split_needed_lists() {
  local layer kind src dest
  touch "$PACKAGE_COMPANY"
  for layer in "${LAYERS[@]}"; do
    layer_present "$layer" || continue
    mkdir -p "$PROFILE_PKGS/$layer"
    for kind in native aur; do
      if [[ "$kind" == "native" ]]; then src="$1"; else src="$2"; fi
      dest="$PROFILE_PKGS/$layer/needed-$kind.txt"
      if [[ "$layer" == "company" ]]; then
        { grep -xFf "$PACKAGE_COMPANY" "$src" || true; } | sort -u > "$dest"
      else
        { grep -vxFf "$PACKAGE_COMPANY" "$src" || true; } | sort -u > "$dest"
      fi
      log "Needed $kind ($layer): $(wc -l < "$dest")"
    done
  done
}

package_status() {
  init_package_paths
  printf 'inventory native: %s\n' "$(wc -l < "$PROFILE_PKGS/pacman-native.txt" 2>/dev/null || echo 0)"
  printf 'inventory aur:    %s\n' "$(wc -l < "$PROFILE_PKGS/yay-foreign.txt" 2>/dev/null || echo 0)"
  if [[ -f "$PACKAGE_REVIEW_FILE" ]]; then
    local header decision_col
    IFS= read -r header < "$PACKAGE_REVIEW_FILE" || true
    decision_col="$(review_column "$header" decision)"
    [[ -n "$decision_col" ]] || decision_col=8
    printf 'review keep:      %s\n' "$(awk -F'\t' -v c="$decision_col" 'NR>1 && $c ~ /^(yes|y|keep|c|company|YES|Y|KEEP|C|COMPANY)$/ {n++} END {print n+0}' "$PACKAGE_REVIEW_FILE")"
    printf 'review drop:      %s\n' "$(awk -F'\t' -v c="$decision_col" 'NR>1 && $c ~ /^(no|n|drop|NO|N|DROP)$/ {n++} END {print n+0}' "$PACKAGE_REVIEW_FILE")"
    printf 'review undecided: %s\n' "$(awk -F'\t' -v c="$decision_col" 'NR>1 && $c=="" {n++} END {print n+0}' "$PACKAGE_REVIEW_FILE")"
  else
    printf 'review:           not started\n'
  fi
  if [[ -f "$PACKAGE_WHITELIST" ]]; then
    printf 'whitelisted:      %s\n' "$(grep -cve '^$' "$PACKAGE_WHITELIST" || true)"
  else
    printf 'whitelisted:      0\n'
  fi
  if [[ -f "$PACKAGE_BLACKLIST" ]]; then
    printf 'blacklisted:      %s\n' "$(grep -cve '^$' "$PACKAGE_BLACKLIST" || true)"
  else
    printf 'blacklisted:      0\n'
  fi
  if layered; then
    local layer kind
    for layer in "${LAYERS[@]}"; do
      for kind in native aur; do
        printf '%-18s%s\n' "$layer $kind:" "$(wc -l < "$PROFILE_PKGS/$layer/needed-$kind.txt" 2>/dev/null || echo 0)"
      done
    done
    return 0
  fi
  if [[ -f "$NEEDED_NATIVE" ]]; then
    printf 'needed native:    %s\n' "$(wc -l < "$NEEDED_NATIVE")"
  else
    printf 'needed native:    0\n'
  fi
  if [[ -f "$NEEDED_AUR" ]]; then
    printf 'needed aur:       %s\n' "$(wc -l < "$NEEDED_AUR")"
  else
    printf 'needed aur:       0\n'
  fi
}

run_packages_command() {
  local sub="${1:-status}"
  init_package_paths
  case "$sub" in
    report|review)
      refresh_package_inventory
      write_package_report
      package_status
      log "Edit the decision column in $PACKAGE_REVIEW_FILE (yes/y/keep or no/n/drop). Blank stays included. The next backup rebuilds the needed lists."
      ;;
    apply) apply_package_review; package_status ;;
    status) package_status ;;
    *) die "unknown packages command: $sub" ;;
  esac
}

# One missing name makes pacman reject the whole list, so retry one by one.
install_each() {
  local list="$1"
  shift
  local pkg
  local failed=()
  while IFS= read -r pkg <&3; do
    [[ -n "$pkg" ]] || continue
    "$@" -S --needed --noconfirm "$pkg" || failed+=("$pkg")
  done 3< "$list"
  [[ "${#failed[@]}" -eq 0 ]] || warn "packages not installed: ${failed[*]}"
}

install_packages() {
  need_cmd pacman
  init_package_paths
  local native="$NEEDED_NATIVE"
  local foreign="$NEEDED_AUR"
  local layer
  if layered; then
    native="$(mktemp)"
    foreign="$(mktemp)"
    for layer in "${LAYERS[@]}"; do
      layer_selected "$layer" || continue
      log "Package layer: $layer"
      cat "$PROFILE_PKGS/$layer/needed-native.txt" >> "$native"
      cat "$PROFILE_PKGS/$layer/needed-aur.txt" >> "$foreign"
    done
  fi

  if [[ ! -s "$native" && ! -s "$foreign" ]]; then
    die "needed package lists are empty. Mark packages in $PACKAGE_REVIEW_FILE, then run backup or: ./bootstrap packages apply --profile $PROFILE"
  fi

  log "Installing bootstrap tools"
  sudo_cmd pacman -S --needed --noconfirm git rsync zstd stow openssh xdg-utils python zsh
  if [[ "$FILE_MANAGER" == "thunar" ]]; then
    sudo_cmd pacman -S --needed --noconfirm thunar
  fi

  if [[ -s "$native" ]]; then
    log "Installing needed native packages"
    sudo_cmd pacman -S --needed --noconfirm - < "$native" || install_each "$native" sudo_cmd pacman
  fi

  if [[ -s "$foreign" ]]; then
    if ! have yay; then
      log "Installing yay"
      sudo_cmd pacman -S --needed --noconfirm base-devel
      local tmp
      tmp="$(mktemp -d)"
      git clone https://aur.archlinux.org/yay.git "$tmp/yay"
      (cd "$tmp/yay" && makepkg -si --noconfirm)
      rm -rf "$tmp"
    fi
    log "Installing needed AUR packages"
    yay -S --needed --noconfirm - < "$foreign" || install_each "$foreign" yay
  fi

  layer_selected base || return 0
  [[ "$FILE_MANAGER" != "thunar" ]] || pacman -Q thunar >/dev/null 2>&1 || die "thunar failed to install"
  pacman -Q visual-studio-code-bin >/dev/null 2>&1 || die "visual-studio-code-bin failed to install"
}
