# tools/settingseffect

Gate "no setting without effect": every key of `etc/settings.schema` must be READ by a program, and what the Settings app
writes into `/etc/taskbar.conf` must be parsed and noticed by the taskbar.

- `consumers.tsv` -- per store file (or per key without a file) the sources that read it and whether the change is live or needs a restart.
- `check.py` -- static check: registry complete, the field name really appears in a reader, Settings' taskbar keys are parsed,
  the taskbar loop compares the conf digest (`tbsconf.digest()`).
- `run.sh` -- runs the check, then counter-probes (reader renamed away / digest dropped / new key without reader = red).
  `SETEFFECT_REBOOT=1` adds the QEMU reboot cycle of `tools/setpersist` (set -> reboot -> read back).

Code under test: `etc/settings.schema`, `kernel/user/settingsd.fi`, `kernel/user/modeapply.fi`, `kernel/user/taskbar/tbsconf.fi`.
Effect of the glass setting on pixels: `tools/glass`. Alignment at boot: `tools/look` (section E).
