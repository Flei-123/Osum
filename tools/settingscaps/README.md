# tools/settingscaps

Gate for the capability rule of the Settings app: a control is only operable when the device or driver can really do what it says;
otherwise it is greyed out and its row names the reason. Never a silent save, never "Saved" without effect.

- `run.sh` -- entry point (host only, no QEMU). Registered in `tools/qa/gates.tsv` as `settingscaps`.
- `check.py` -- static checks and log checks:
  1. every operable field of `kernel/user/settings.d/builtin.settings` has `needs <cap>` or `free` on the line before it;
  2. every widget id of `kernel/user/settings/setids.fi` is mapped in `setcapin.fi` / `setcapnet.fi` / `setcapsys.fi` or listed in `free.txt`;
  3. the page logs of the host preview: without hardware the controls named in `expect.txt` print `settings: caps off id=<n> cap=<name> why=<reason>`
     (reason resolved from the catalogue); with `fake=all` none of them does.
- `free.txt` -- widget ids that need no hardware on purpose (one name per line, `#` comments). An id that is also mapped must be removed here.
- `expect.txt` -- `<page> <cap> <minimum greyed controls without hardware>`.

Counter-proofs in `run.sh`: four planted source mutants and the tree before the change (`SETTINGSCAPS_OLD`, default `origin/main`, with the new preview tool overlaid)
must be red. Capability source: `lib/shell/hwcaps.fi`; gate API of the app: `kernel/user/settings/setcaps.fi`; fake hardware: `tools/settingspreview` (`fake=`).
