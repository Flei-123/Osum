# fuilayout

Layout and corner-radius gates for fUi windows.

- `run.sh <odb-image>`: boots the ODB image at two window scales (`small` = uiscale 2, `mid` = uiscale 1 on the 1024x768 BIOS framebuffer), opens every `settings://` route from `kernel/user/settings.d/settings.routes` plus Explorer and Store, dumps the scene tree with `a11y.tree` and checks it.
- `check.py <tree dirs>`: `overlap` (two leaf nodes intersect by 2 px or more in both axes), `zero` (empty leaf) and `overflow` (leaf crosses the left or right window edge) are violations; `clipped` (below the window bottom or the status line, i.e. scrolled content) is only counted. Ratchet in `baseline.tsv` (may only shrink, `--update` rewrites it). `--selftest` proves the checker on a synthetic tree.
- `radii.py`: counts corner-radius arguments of `cv_round*`/`cv_ring*`/`round_rect`/`round_ring`/`rrect` that are hard-coded instead of coming from the theme (`--list` prints them, `--update` rewrites `radii_baseline.tsv`, may only shrink).
- `drive.py <image> <outdir> <small|mid> [apps]`: the collector used by `run.sh`.
