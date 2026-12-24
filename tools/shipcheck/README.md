# tools/shipcheck

Ratchet: every `/bin/<name>` string in `kernel/user`, `kernel/app` and `lib`, and every program with its own
build recipe (`kernel/user/<name>/build.sh`), must be in the default program lists of `tools/usbimg/build.sh`
(the image the OTA feed is built from).

- Run: `bash tools/shipcheck/run.sh` (host only, gate `shipcheck`).
- `known-gaps.tsv`: accepted gaps with their reason. `OPEN GAP` lines are bugs waiting for a fix; a line that
  stops being a gap turns the gate red, so the list only shrinks.
