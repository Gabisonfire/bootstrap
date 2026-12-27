# Desktop bootstrap

Rebuild or refresh an Arch-based KDE Plasma machine from this folder.

Two profiles:

- `profiles/home` — this PC (`gab-pc`)
- `profiles/work` — stub, fill in later

The hostname map is `machines.conf`.

## What gets saved

System settings are small and go into this git repo:

- KDE Plasma / KWin / GTK settings, including `kglobalshortcutsrc`, custom command shortcuts in `~/.local/share/kglobalaccel`, and any home scripts those shortcuts run
- `fstab`, hostname, locale, sshd, SDDM, GRUB, mkinitcpio, enabled systemd units, user crontab
- Explicit pacman packages and AUR/foreign packages, plus curated needed lists for install
- Folders listed in `profile.conf`
- User symlinks, rewritten as a GNU Stow tree under `profiles/<name>/stow`. Backup writes `CHECKSUMS` for every repo file and verifies it; clone and install run the same check. If Cursor rewrites the stowed `settings.json` after a pull, verify warns and still accepts the pulled git content.
- Home extras: shell dotfiles, look-and-feel, custom `~/.local/bin` scripts
- oh-my-zsh, installed into `~/.oh-my-zsh` when the saved `.zshrc` uses it
- Thunar, installed and set as the default file manager, with `Meta+E` bound to Thunar and the Dolphin `Meta+E` shortcut removed
- Cursor / VS Code settings, keybindings, and snippets in the `editors` stow package
- Visual Studio Code (`visual-studio-code-bin`), installed with the other needed AUR packages

Git repos owned by you are not copied. Their remotes go in `profiles/<name>/data/git-repos.txt` and install clones them.

Large files that do not belong in git, such as icon and cursor packs, go into a compressed bulk snapshot with the secrets.

## Drop folder: `~/Documents/_backup`

Put anything you want kept in `~/Documents/_backup`. The backup job compresses that folder and syncs it incrementally to `/mnt/cold/backups/_backup`. System snapshot files do not go there.

## Secrets

The git tree never stores private keys, `~/.secure`, kube/aws/gnupg material, or other credentials.

Install keeps the fresh `/` and `/boot/efi` entries, then asks before adding the saved `/mnt` mounts and `~/.secure` so storage can come up.

If local or cold secret storage is available after that, SSH keys and kube/aws/gnupg are restored from it. If storage is missing, install prompts for those secrets instead.

The work profile sets `USE_COLD=0` and does not use the home NAS.

Secrets stay in `bootstrap/.local/secrets` and, when cold storage is mounted, `/mnt/cold/backups/<host>/<profile>/secrets`.

Icon packs and other large look-and-feel trees stay in `bootstrap/.local/bulk/<profile>` and `/mnt/cold/backups/<host>/<profile>/bulk/archives`. Install restores them from the local snapshot or the latest cold archive.

## Commands

```bash
cd ~/Documents/bootstrap

# Capture the current machine
./bootstrap backup --profile home

# Also convert live symlinks to the stow tree
./bootstrap backup --profile home --live-stow

# Commit stripped files and push, then sync cold storage
./bootstrap backup --profile home --git --cold

# Generate the package review list, then mark drops in review.tsv
./bootstrap packages report --profile home

# After clone, confirm the repo is complete
./bootstrap verify --profile home

# Fresh OS (Arch + KDE already installed)
./bootstrap install --profile home

# Skip checksum write/verify when needed
./bootstrap backup --profile home --skip-checksum
./bootstrap install --profile home --skip-checksum

# Daily timer
./bootstrap timer --profile home
```

## From-scratch outline

1. Install Arch (or EndeavourOS) with KDE Plasma, a user, NetworkManager, and sudo.
2. Install `git`, clone this repo to `~/Documents/bootstrap`.
3. Run `./bootstrap verify --profile home`. Stow package folders hold dotfiles, so `ls` looks empty unless you use `ls -A`. Verify checks `CHECKSUMS` and that those package files are present. A local Cursor rewrite of the stowed `settings.json` is reported as a warning when the pulled git file still matches. Pass `--skip-checksum` to bypass that check.
4. Run `./bootstrap install --profile home`. Install also clones oh-my-zsh, sets the login shell to `zsh` when the saved `.zshrc` needs it, installs Thunar, and sets Thunar as the default file manager. Pass `--skip-checksum` to install without verifying `CHECKSUMS`.
5. Confirm the saved `/mnt` mounts and enter `~/.secure` when prompted so cold storage can mount.
6. Re-login so the new `zsh` login shell and Plasma settings take effect.

Work installs use `--profile work` and skip cold storage.

## Package review

Backup keeps a full inventory of explicit pacman and yay packages. Install uses only the curated needed lists:

- `profiles/<name>/packages/needed-native.txt`
- `profiles/<name>/packages/needed-aur.txt`

Generate the review list with:

```bash
./bootstrap packages report --profile home
```

`review.tsv` is sorted by install date, newest first. It includes the package description, install date, whether the name appears in shell history, and the most recent matching command. Pacman and yay install commands are skipped in `history_cmd`. Edit the `decision` column:

- `no`, `n`, or `drop` — exclude the package from a fresh install and add it to `blacklist.txt`
- `yes`, `y`, or `keep` — keep the package and add it to `whitelist.txt`
- blank — keep it for now, and show it again on the next review

The next `backup` or `packages report` moves approved packages onto `profiles/<name>/packages/whitelist.txt` and dropped packages onto `blacklist.txt`, hides both from later reviews, and rewrites the needed lists. Remove a name from those lists if you want that package back in the review. `packages apply` does the needed-list rebuild without a full backup.

When a backup adds packages to `review.tsv`, it sends a desktop notification listing the new names.

## Cold storage layout

```
/mnt/cold/backups/_backup/current/     # live copy of ~/Documents/_backup
/mnt/cold/backups/_backup/archives/    # dated .tar.zst snapshots of that folder
/mnt/cold/backups/<hostname>/<profile>/secrets/
/mnt/cold/backups/<hostname>/<profile>/bulk/archives/  # icons + secrets
```

## Timer

`bootstrap-backup.timer` runs daily as a user systemd unit:

```
./bootstrap backup --git --cold
```

It needs the NAS mounted and git SSH access. Linger is enabled when possible so the timer can run off-session. If that backup adds packages to review, it sends a desktop notification.
