# tools/linuxapps

Gates that run Linux apps (Firefox, htop, ffmpeg ...) in the Osum guest under QEMU. Entry point: `gate.sh <workdir> <outdir>`
(stages F3..F9, expected results in `expected-red.txt`); each stage has a `*.sh` driver and a `*check*.py` verdict.
`run.sh` builds the disk image; a gate's `BLOCKS` is a floor, `imagesize.py` grows it with the content
(test: `imagesize-test.sh`, gate `imagesize`).

- `firefox-dlopen.txt` lists the libraries Firefox only dlopen()s; `prep-firefox.sh` bundles them, `mkpack.sh` checks them.
- F9 caption buttons (`csdbar.sh`, verdict `csdcheck.py`): Firefox draws its own title strip with minimize/maximize/close.
  The pointer scripts `csdsteps.sh` (drag, edge resize, maximize and minimize by button), `csdsteps2.sh` (double click maximizes
  and restores) and `csdsteps3.sh` (close button) share `csdpointer.sh` and are chosen with `CSD_STEPS=`.
  - Counter-probe: `CSD_LEGACY=1` starts Firefox with `GTK_CSD=0` + system title bar (the old launcher) -> no caption buttons.
  - Scales: `CSD_KARGS=uiscale=2` (200 %), `CSD_KARGS=edid=$(python3 -I tools/fracscale/edid.py 293 165)` with
    `CSD_SCREEN_W=1920 CSD_SCREEN_H=1080` (150 %).
  - The launcher on the device is `kernel/user/xfxrun.fi` + `assets/xfx/user.js`; `csdcheck.py` also checks that neither forces a system title bar.

`fxmenu.sh <workdir> <outdir>` (not part of `gate.sh`) opens Firefox's app menu and context menu with the task bar
running and wayd under uid 1000: menu layer, no black border, keys, Escape, click beside, one task bar button.
`fxmenucheck.py` judges; `guest-fxmenu-boot.sh` / `guest-fxmenu.sh` run in the guest.

`fxfull.sh <workdir> <outdir>` (not part of `gate.sh`) asks for fullscreen and leaves it: Firefox freezes its toolbar with
the request until the compositor answers, so an unanswered `set_fullscreen` kills the toolbar and every menu. The steps run
inside Firefox (`fxfull.cfg`, loaded by `fxfull-autoconfig.js`); `guest-fxfull-boot.sh` starts wayd in the guest.
