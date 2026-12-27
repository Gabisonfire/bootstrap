# Work profile

This profile is a stub so home and work stay split.

When you are ready:

1. Edit `profile.conf` (folders, extras, git remote if it should differ).
2. Run `./bootstrap backup --profile work`.
3. Run `./bootstrap install --profile work` on the work machine.

Do not reuse the home stow tree or package lists here.

Work machines do not mount `/mnt/cold`. Keep `USE_COLD=0`. Backup still writes local bulk and secret snapshots under `bootstrap/.local`. Install prompts for secrets because cold storage is unavailable.
