# tools/setpersist

Gate for "settings survive a reboot" (Surface Laptop 4 lost its display scale at every start).

- `run.sh` -- boots a QEMU guest twice on the same disk. Boot 1 sets every key of `etc/settings.schema` to a non-default
  value through `act call settings.set`, boot 2 reads all of them back. A mutant settingsd that stores nothing must go red.
- `plan.py` -- builds the guest scripts from the schema and judges the output (`set`, `get`, `check`).
  `GUEST_SKIP` lists keys a script guest cannot change; keys stored under `/run/` are runtime state and skipped.
- `audio.sh` -- same cycle with a sound card (intel-hda): `sound.volume`/`sound.mute` must be in `/etc/settings.db`, also when the
  posted value equals what the card already holds (the UI sets the card first), and are re-applied after the reboot.
- `desktop.sh` -- desktop boot with an EDID that suggests 150 % and a stored `display.scale=200`: the stored value must win.

Code under test: `kernel/user/settingsd.fi` (value store + `restore_stored`), `kernel/user/scaleput.fi`,
`kernel/user/settings/setdisplay.fi` (`apply_scale`), `etc/settings.schema`.
