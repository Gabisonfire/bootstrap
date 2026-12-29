# Work profile

Rebuilds the work machine (EndeavourOS + KDE Plasma) without storing anything that names the employer, and without storing any credential.

## Backup

```bash
./bootstrap backup --profile work         # capture, strip, check
./bootstrap backup --profile work --git   # same, then commit and push to the work branch
./bootstrap scan --profile work           # check what git would commit
```

1. Allowlisted files are copied to `.local/stage`, which git ignores.
2. Lines, shell functions and JSON entries matching the private term list or a credential pattern are removed.
3. The result is checked again. Any match stops the backup before the repo tree changes.
4. The full git tree and the commit identity are checked before each commit.

Backup never modifies live files, and they are never linked to the repo.

## Dotfiles

| Where | What |
| --- | --- |
| Private dotfiles repo, `~/Documents/dotfiles` | Live files, including every company config: full `.zshrc`, AWS, gcloud, Kubernetes, editor rules and MCP |
| `profiles/work/stow` | Stripped copies of the generic files listed in `STOW_INCLUDE` |

A base install uses the stripped copies, placed in `~/.local/share/bootstrap/stow/work`. The company layer clones the private repo and links it over them, so its full versions win. Relink at any time:

```bash
./bootstrap stow --profile work
```

Configs only: no folders, nothing from `~/Documents`, and no scripts run by custom shortcuts. Dotfiles that are symlinks are saved by content, wherever the link points.

## Layers

| | base | company |
| --- | --- | --- |
| Packages | everything else | `packages/company.txt` |
| Editor extensions, services | everything else | `COMPANY_*` lists in `profile.conf` |
| kubectl plugins | | all |
| Dotfiles | stripped copies | private dotfiles repo |
| KDE, OS settings, shell, oh-my-zsh | all | |
| Prompts | git identity, SSH, GPG, term list, GitHub | dotfiles repo URL, API key, AWS and Google Cloud sign-in |

```bash
./bootstrap install --profile work                   # both
./bootstrap install --profile work --layer base
./bootstrap install --profile work --layer company   # on top of base
./bootstrap packages install --profile work --layer company   # packages only
```

`stow` and `secrets` accept `--layer` too.

New packages go to base. In `packages/review.tsv`, put `c` in `decision` to keep a package in `company` (or set `layer` to `b`/`base` or `c`/`company`), then run `./bootstrap packages apply --profile work`. For packages no longer in the review, edit `packages/company.txt`.

On a machine with only base installed, backup keeps the saved company lists unchanged.

## Local only, never in git

| Path | Content |
| --- | --- |
| `.local/sanitize/work.terms` | Private term list. Backup refuses to run without it. |
| `.local/machines.conf` | Maps this hostname to the profile. Install writes it. |
| `.local/withheld/work/` | Private lines removed by the last backup. No credentials. |

All are lost with the disk. Keep a copy in the password manager.

## Install

```bash
git clone -b work git@github.com:Gabisonfire/bootstrap.git ~/Documents/bootstrap
cd ~/Documents/bootstrap
./bootstrap install --profile work
./bootstrap secrets --profile work   # rerun only the prompts
```

Install prompts for the git identity, SSH keys, term list, API key, GPG key and the private dotfiles repo URL, then offers the CLI sign-ins. Each can be skipped.

Not covered: disk encryption and partitions, browser profiles, VPN profiles, documents, git checkouts, and endpoint agents that need an installer from IT.
