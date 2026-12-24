# tools/wallpaper

Gate for the wallpapers that ship with the system and for the one loader that shows them
(`kernel/user/uikit/wpimage.fi`, area filter `wpshrink.fi`; callers: desktop, slideshow, lock screen, sign-in, icon window).

- `run.sh` — the gate (`heavy bash tools/wallpaper/run.sh`, 4 QEMU boots): static file check with counter-proofs,
  host test of the area filter (`tests/wpshrink/shrink.fi`) with a sampling-filter mutant, booted desktops.
- `check.py` — every `assets/wallpaper-*.*` / `assets/wallpapers/*` picture must be decodable (PNG, baseline or progressive JPEG, in the
  loader's limits), at least half as wide as the reference screen (2496 px) and above a Laplacian-variance floor.
  A file below the width bar needs a line in `lowres.tsv`; the line goes away when the file is replaced by a bigger one.
- `measure.py` — sharpness measure (Laplacian variance of the "cover" fit) shared by the checks.
- `mkcases.py` — makes the 480 px baseline (`old480.osym`) and the 4K dot grid the device gate boots with.
- `devcheck.py` — judges one booted desktop (reference fit, sharpness, shrink averaging).

The default wallpaper is `wallpaper=` in `editions/standard.conf`; the `shipped` case boots with that picture (`devcheck.py`).
Replacing the sea photo: put a bigger JPEG at `assets/wallpaper-sea.jpg`, delete its line in `lowres.tsv`.
