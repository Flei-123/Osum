# tools/shellglass

One glass from one stylesheet (`kernel/user/fuiscene/lookfile`, `page/pageshell.fi`, `taskbar/tbink.fi`).

- `run.sh` host gate: the stylesheet check (`oracle.fi`), the bar's ink coverage, and `sources.sh` (no shell surface has
  colours of its own, no theme plate or theme text colour inside a pane), each with a negative control.
- `pictures.sh` guest gate: bar, control centre, start menu and settings take `foreign.fss` while running, `broken.fss` is
  refused (pixels, `judge.py`). `theme.sh` guest gate: import, apply, revert, save-as, export and remove take the stylesheet along.
- `boot.sh <tree> <outdir> <script>` one guest boot with pictures; `scene.txt` the surfaces, `switch.txt` swaps in
  `foreign.fss` and then `broken.fss` while everything runs.
