# tools/certus

Gate and helpers for the Certus browser on OrientOS.

- `toolchain.sh` picks the Firn compiler of the Certus tree (its `firn.toolchain`), sourced by `ensure.sh` and
  `kernel/user/certus/build.sh`; checked by the `stdapps` gate.
- `run.sh [--schnell] [outdir]` the full gate (build, ELF checks, page, JavaScript, time to picture, soak, store
  install, section 10 below). Run it through `/root/jarvis/bin/heavy`. `CERTUS_REPO` selects the Certus tree,
  `CERTUS_ONLY_UI=1` runs only the build and section 10, `CERTUS_REUSE=1` also skips the build (kernel and image of an
  earlier run in the same output directory), `CERTUS_UI_CASES="s100 s150 s200"` selects the scale cases.
- `ui.sh` section 10, sourced by `run.sh`: a real mouse click (PS/2 through the QEMU monitor) must reach the page
  handler, a double click on the title strip must maximise the window and the page must fill it, the page must be drawn
  at the system scale (`uiscale=1|2`), the tabs sit in the server title bar (no second bar). Counter-probe: a press
  without release leaves the box blue.
- `uishot.py` pixel helper of `ui.sh` (finds the window from the page colours, writes the monitor script).
- `uiold.sh` counter-run of section 10, sourced after `ui_gate`: the same click / maximise / one-bar checks against
  an older Certus tree (`CERTUS_OLD_REPO`, default: `CERTUS_OLD_REV` unpacked from `CERTUS_REPO`); they must FAIL
  there. `CERTUS_NO_OLD=1` skips it.
- `pixel.py`, `color.py` pixel statistics of the page dumps; `ensure.sh` build cache; `package.sh` store package;
  `linuxprobe.sh` the old Linux binary probe.

Build recipe of the ELF: `kernel/user/certus/README.md`; support trees: `tools/osum/` in the Certus repo.
