# tools/devpush -- the developer's short way onto a device

`bash tools/devpush/push.sh <program> [--device <id>]` builds one program of `kernel/user`, sends it over the
JARVIS bridge, replaces `/bin/<program>` and every `/apps/*.osp/start` copy of it, and restarts the running app.
`--rollback` puts the previous version back. No OTA feed, no reboot.

- Only with developer mode on the device (`docs/DEVMODE.md`); signature and permission checks of normal users are untouched.
- SHA-256 is compared after the upload and after the swap. An app that does not stay up is rolled back by itself.
- Protected programs (`targets.PROTECTED`) and new programs go through the OTA feed. So does every kernel change.
- The next `ota apply` writes the feed's version over a pushed program.

Modules: `push.sh` (build), `push.py` (command line), `pushflow.py` (steps), `targets.py` (paths), `device.py` (bridge).
Gate `devpush`: `bash tools/devpush/run.sh`.
