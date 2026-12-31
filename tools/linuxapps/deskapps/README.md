# tools/linuxapps/deskapps

Desktop apps (LibreOffice, the Craft apps) started on the OrientOS desktop in QEMU.

- `prep.sh <workdir> [app.deb]...`: guest root from the pinned glibc runtime, the LibreOffice set and the given packages.
- `gate.sh` (gate `deskapps`): Writer saves a .docx, Impress keeps running, GridCraft saves.
- `share.sh` (gate `deskappshare`): LibreOffice started by `lxapp` survives the start and stop of a second app (one
  shared `wayd`, `kernel/user/waydsession.fi`).
- `probe.conf`: rows for `tools/linuxapps/guiapps-gate.sh` (select it with `GUIAPPS_CONF`).
- `steps/<name>.steps` (else `steps/default.steps`): keys and screenshots the host plays against one app (`GUIAPPS_STEPS`).
- Networking (the Craft launcher downloads apps): `GUIAPPS_KARGS="nic nip=10.0.2.15/24 ngw=10.0.2.2"` with
  `QEMU_EXTRA="-netdev user,id=n0 -device e1000,netdev=n0"`.

The matrix of results is in `docs/linux-apps-matrix.md`; the Store packages come from `../lxstore/mkdebpkgs.py`.
