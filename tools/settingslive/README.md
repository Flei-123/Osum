# tools/settingslive

Gate: a change made in Settings reaches the whole screen at once, for an ordinary (non-root) account.

- `run.sh` — entry point (run through `heavy`); boots the tree and then a copy with the old behaviour.
- `drehbuch.txt` — guest steps: Light to Dark, new background picture, one the account may not read, minimise Settings.
- `judge.py` — pixel checks on the screenshots; `--expect-red` is the counter-proof.
- `mutate.py` — the registry of old behaviours that must turn the gate red.
- `fixtures.py` — test account, autologin and the red test picture.

Related: `tools/setpersist` (stored values), `tools/darksync` (colour scheme as root), `tools/deskicons`.
