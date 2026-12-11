# tools/certus

Gate and helpers for the Certus browser on OrientOS.

- `run.sh [--schnell] [outdir]` the full gate (build, ELF checks, page, JavaScript, time to picture, soak, store
  install, section 10 below). Run it through `/root/jarvis/bin/heavy`. `CERTUS_REPO` selects the Certus tree,
  `CERTUS_ONLY_UI=1` runs only the build and section 10.
- `ui.sh` section 10, sourced by `run.sh`: a real mouse click (PS/2 through the QEMU monitor) must reach the page
  handler, a double click on the title strip must maximise the window and the page must fill it, the page must be drawn
  at the system scale (`uiscale=1|2`), the tabs sit in the server title bar (no second bar). Counter-probe: a press
  without release leaves the box blue.
- `uishot.py` pixel helper of `ui.sh` (finds the window from the page colours, writes the monitor script).
- `pixel.py`, `color.py` pixel statistics of the page dumps; `ensure.sh` build cache; `package.sh` store package;
  `linuxprobe.sh` the old Linux binary probe.

Build recipe of the ELF: `kernel/user/certus/README.md`; support trees: `tools/osum/` in the Certus repo.
