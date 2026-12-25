# tools/settingslive

Gate: a change made in Settings reaches the whole screen at once, for an ordinary (non-root) account, and is still
there after a restart.

- `run.sh` — entry point (run through `heavy`): the table check, two boots of the tree, two of a copy with the old
  behaviour (which must fail).
- `controls.tbl` + `controls.py` — one row per widget id of Settings: where the value is kept and who acts on it. Red
  for a new control without a row, a store path a normal account cannot use, a missing consumer, a settings file that
  updates leave behind, or a theme value the taskbar would not notice. Runs without a guest.
- `drehbuch.txt` / `effects.txt` — guest steps: colour mode and wallpaper; shadow, fonts, transparency, pointer size.
- `judge.py` — pixel checks on the screenshots; `--effects` picks the second set, `--expect-red` is the counter-proof.
- `stored.py` — reads the guest disk after the run: the changes must be in the files.
- `mutate.py` — the registry of old behaviours that must turn the gate red.
- `fixtures.py` — test account, autologin and the red test picture.

Related: `tools/setpersist` (stored values), `tools/darksync` (colour scheme as root), `tools/deskicons`.
