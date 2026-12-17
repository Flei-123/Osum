# tools/foreignapps

Host converter from foreign packages (.deb, AppImage type 2) to a local app package in the
Store Linux-app layout (`lx.*` files + opk). Design: `docs/FOREIGN-APPS.md`.

- Entry point: `foreignapp.py inspect|convert <file>` (plan as JSON; `convert` also builds the opk).
- Modules: `fa_deb` (ar + control + data tar), `fa_appimage` (type 2 squashfs offset + unsquashfs),
  `fa_desktop` (.desktop, icon), `fa_runtime` + `runtimes.tsv` (shared runtimes), `fa_safe` (safe
  extraction), `fa_plan` (inspection, conflicts, trust), `fa_build` (reuses `tools/linuxapps/lxstore/mkpkgs.py`).
- Test: `bash tools/foreignapps/run.sh` (unit tests with generated fixtures, runtime-registry mutant;
  `FA_REAL_DEB=<file.deb>` adds a real Debian package). Needs `dpkg-deb`, `mksquashfs`, `unsquashfs`, `xz`.
- Not built yet: the guest-side dialog and unpacking (see the stage plan in the doc).
