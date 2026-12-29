#!/usr/bin/env bash
# KDE Plasma settings capture and restore.

KDE_CONFIG_FILES=(
  kdeglobals
  kwinrc
  kwinrulesrc
  kwinoutputconfig.json
  plasmarc
  plasmashellrc
  plasma-org.kde.plasma.desktop-appletsrc
  plasmanotifyrc
  plasma-localerc
  kscreenlockerrc
  kcminputrc
  kxkbrc
  kglobalshortcutsrc
  khotkeys
  khotkeysrc
  ksmserverrc
  ksplashrc
  krunnerrc
  klipperrc
  dolphinrc
  konsolerc
  katerc
  spectaclerc
  powerdevilrc
  breezerc
  gtkrc
  gtkrc-2.0
  mimeapps.list
  Trolltech.conf
  kded5rc
  kdedefaults
  systemsettingsrc
  baloofilerc
)

KDE_CONFIG_DIRS=(
  gtk-2.0
  gtk-3.0
  gtk-4.0
  Kvantum
  plasma-workspace
  kdedefaults
  autostart
  systemd/user
)

KDE_SHARE_DIRS=(
  plasma
  kwin
  konsole
  kxmlgui5
  kglobalaccel
  aurorae
  color-schemes
  plasma_icons
  sddm
  kscreen
)

backup_kde() {
  log "Saving KDE Plasma settings"
  local dest_cfg="$PROFILE_KDE/config"
  local dest_share="$PROFILE_KDE/share"
  mkdir -p "$dest_cfg" "$dest_share"

  local name
  for name in "${KDE_CONFIG_FILES[@]}"; do
    copy_file "$BOOTSTRAP_HOME/.config/$name" "$dest_cfg/$name"
  done
  for name in "${KDE_CONFIG_DIRS[@]}"; do
    if [[ -d "$BOOTSTRAP_HOME/.config/$name" ]]; then
      copy_tree "$BOOTSTRAP_HOME/.config/$name" "$dest_cfg/$name"
    fi
  done
  for name in "${KDE_SHARE_DIRS[@]}"; do
    if [[ -d "$BOOTSTRAP_HOME/.local/share/$name" ]]; then
      copy_tree "$BOOTSTRAP_HOME/.local/share/$name" "$dest_share/$name"
    fi
  done

  if [[ -f "$BOOTSTRAP_HOME/.config/konsave/conf.yaml" ]]; then
    copy_file "$BOOTSTRAP_HOME/.config/konsave/conf.yaml" "$PROFILE_KDE/konsave-conf.yaml"
  fi

  backup_kglobalaccel_commands
}

# Custom Plasma shortcuts launch commands from ~/.local/share/kglobalaccel.
# Copy any home files those commands run, such as helper scripts.
backup_kglobalaccel_commands() {
  local src="$BOOTSTRAP_HOME/.local/share/kglobalaccel"
  local dest="$PROFILE_KDE/shortcut-commands"
  rm -rf "$dest"
  # Shortcut scripts can live anywhere in home, including Documents.
  sanitize_enabled && return 0
  [[ -d "$src" ]] || return 0

  local desktop exec_line token path rel
  shopt -s nullglob
  for desktop in "$src"/*.desktop; do
    exec_line="$(awk -F= '/^Exec=/{sub(/^Exec=/,""); print; exit}' "$desktop")"
    [[ -n "$exec_line" ]] || continue
    exec_line="${exec_line//\$HOME/$BOOTSTRAP_HOME}"
    exec_line="${exec_line//\~/$BOOTSTRAP_HOME}"
    for token in $exec_line; do
      path="$token"
      [[ "$path" == "$BOOTSTRAP_HOME"/* ]] || continue
      [[ -f "$path" ]] || continue
      rel="${path#"$BOOTSTRAP_HOME"/}"
      copy_file "$path" "$dest/$rel"
    done
  done
  shopt -u nullglob
}

restore_kglobalaccel_commands() {
  local src="$PROFILE_KDE/shortcut-commands"
  [[ -d "$src" ]] || return 0
  log "Restoring files used by custom KDE shortcuts"
  rsync -a "$src"/ "$BOOTSTRAP_HOME"/
}

restore_kde() {
  log "Restoring KDE Plasma settings"
  local src_cfg="$PROFILE_KDE/config"
  local src_share="$PROFILE_KDE/share"
  mkdir -p "$BOOTSTRAP_HOME/.config" "$BOOTSTRAP_HOME/.local/share"

  if [[ -d "$src_cfg" ]]; then
    rsync -a "$src_cfg"/ "$BOOTSTRAP_HOME/.config"/
  fi
  if [[ -d "$src_share" ]]; then
    rsync -a "$src_share"/ "$BOOTSTRAP_HOME/.local/share"/
  fi
  restore_kglobalaccel_commands
  warn "Log out and back in (or reboot) so Plasma reloads the restored settings."
}

set_mime_default() {
  local desktop="$1"
  local mime="$2"
  local file="$BOOTSTRAP_HOME/.config/mimeapps.list"
  mkdir -p "$BOOTSTRAP_HOME/.config"
  python3 - "$file" "$desktop" "$mime" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
desktop = sys.argv[2]
mime = sys.argv[3]
text = path.read_text(encoding="utf-8") if path.exists() else ""
lines = text.splitlines()
sections = {"[Default Applications]": False, "[Added Associations]": False}
out = []
current = None
seen = {key: False for key in sections}

def flush_missing(section_name):
    if section_name in sections and not sections[section_name]:
        out.append(f"{mime}={desktop}")
        sections[section_name] = True

for line in lines:
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        flush_missing(current)
        current = stripped
        if current in seen:
            seen[current] = True
        out.append(line)
        continue
    if current in sections and stripped.startswith(f"{mime}="):
        out.append(f"{mime}={desktop}")
        sections[current] = True
        continue
    out.append(line)

flush_missing(current)
for section_name, present in seen.items():
    if not present:
        if out and out[-1] != "":
            out.append("")
        out.append(section_name)
        out.append(f"{mime}={desktop}")

path.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
}

set_default_file_manager() {
  need_cmd thunar
  need_cmd python3
  [[ -f /usr/share/applications/thunar.desktop ]] || die "thunar.desktop is missing"
  log "Setting Thunar as the default file manager"
  set_mime_default thunar.desktop inode/directory
  set_mime_default thunar.desktop application/x-wayland-gnome-saved-search
  if have qtpaths || have qtpaths6; then
    xdg-mime default thunar.desktop inode/directory >/dev/null 2>&1 || true
  fi
  grep -q '^inode/directory=thunar.desktop' "$BOOTSTRAP_HOME/.config/mimeapps.list" \
    || die "failed to set Thunar as the default file manager"
}

set_thunar_shortcut() {
  local desktop_id="{73c9109a-156e-4fa7-b83a-2f18c9ea43a8}.desktop"
  local desktop_dir="$BOOTSTRAP_HOME/.local/share/kglobalaccel"
  local shortcut_file="$BOOTSTRAP_HOME/.config/kglobalshortcutsrc"
  need_cmd python3
  log "Setting Meta+E to Thunar and removing the Dolphin shortcut"
  mkdir -p "$desktop_dir" "$BOOTSTRAP_HOME/.config"
  cat > "$desktop_dir/$desktop_id" <<'EOF'
[Desktop Entry]
Exec=thunar
Name=thunar
StartupNotify=false
Type=Application
X-KDE-GlobalAccel-CommandShortcut=true
EOF
  chmod 700 "$desktop_dir/$desktop_id"
  python3 - "$shortcut_file" "$desktop_id" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
thunar_id = sys.argv[2]
thunar_section = f"[services][{thunar_id}]"
dolphin_sections = {
    "[services][org.kde.dolphin.desktop]",
    "[org.kde.dolphin.desktop]",
    "[dolphin]",
}
text = path.read_text(encoding="utf-8") if path.exists() else ""
lines = text.splitlines()
out = []
current = None
seen_thunar = False
seen_dolphin = False

def strip_meta_e(value: str) -> str:
    parts = value.split(",")
    cleaned = []
    for i, part in enumerate(parts):
        keys = [key for key in part.split("\t") if key and key != "Meta+E"]
        if i == 0 and not keys:
            cleaned.append("none")
        elif keys:
            cleaned.append("\t".join(keys))
        elif i == 0:
            cleaned.append("none")
        else:
            cleaned.append(part if part != "Meta+E" else "none")
    return ",".join(cleaned)

for line in lines:
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        current = stripped
        if current == thunar_section:
            seen_thunar = True
        if current in dolphin_sections:
            seen_dolphin = True
        out.append(line)
        continue
    if current == thunar_section and stripped.startswith("_launch="):
        out.append("_launch=Meta+E")
        continue
    if current in dolphin_sections and stripped.startswith("_launch="):
        out.append("_launch=none")
        continue
    if current != thunar_section and "=" in line and "Meta+E" in line:
        key, value = line.split("=", 1)
        out.append(f"{key}={strip_meta_e(value)}")
        continue
    out.append(line)

if not seen_dolphin:
    if out and out[-1] != "":
        out.append("")
    out.append("[services][org.kde.dolphin.desktop]")
    out.append("_launch=none")
if not seen_thunar:
    if out and out[-1] != "":
        out.append("")
    out.append(thunar_section)
    out.append("_launch=Meta+E")

path.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
  if have qdbus6; then
    qdbus6 org.kde.kglobalaccel /kglobalaccel reparseConfiguration >/dev/null 2>&1 || true
  fi
}
