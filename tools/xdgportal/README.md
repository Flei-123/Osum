# tools/xdgportal

Proves the desktop bus of Linux apps: reference `dbus-daemon`, `portald` (`kernel/user/portal/`), started by
`kernel/user/xdgsession.fi`.

- `run.sh` (gate `xdgportal`, host only): portald against the host's `dbus-daemon`, driven by GDBus (`client.py`),
  with a fake picker. Counter-proof: without portald the portal name has no owner.
- `qemu.sh [XDGPORTAL_WD=...]` (gate `xdgportalqemu`): a GTK 3 app and an Electron app started with
  `lxapp <name> start` open the OrientOS file dialog, read the chosen file and raise a toast. `prep.sh` builds the
  guest root, `guest/` is what runs inside. Counter-proof: without portald there is no dialog answer.

The Electron app runs with `--no-sandbox` for the same reason as the `vscodium` gate (`tools/vscodium/README.md`).
