# tools/statekeep

Gate for `kernel/user/statekeep.fi`: volume, mute and brightness set from the quick menu,
the Settings sound page, the media keys and the mute hotkey must reach settingsd over the
action bus, otherwise they are lost at power off (sound card and backlight forget them).

- Run: `bash tools/statekeep/run.sh` (host only, seconds). Includes a counter-proof.
- Backend restore after boot (value set over the bus -> reboot -> same value): `tools/setpersist`.
