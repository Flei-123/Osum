# enroll2

Gate for token enrollment: a stick image with `/etc/jarvis/enroll.token` and without `device.key` pairs every machine on its own.

- `run.sh` is the entry point (`tools/qa/gates.tsv`, name `enroll2`). It starts a local test bridge (`tools/bridge-server/bridge_server.py` behind `tools/stab/tlsfront.py`, own token, own pairing book, never the live server), builds the stick, boots VMs and reads the book.
- `lib.sh` holds the helpers (bridge, build, VM start, install, reading files from the installed root partition).
- `book.py` prints the pairing book of the test bridge (id, name, mac, owner, hardware id); `plan.mjs` runs Jarvis `lib/bridgeEnroll.js` on it to get the device names (`NAME`, `NAME-2`).
- Needs qemu, OVMF, node, python3 with `cryptography`, `$JARVIS_LIB/bridgeEnroll.js`.
- Related gates: `devname` (live name rule, installer name), `bridge`, `bridge2`.
- The jarvisd token guard: a VM with the untouched QEMU MAC (52:54:00:12:34:56) sends no token (section 2b); `info` carries `hw=<hex8>` (stable machine id from `/proc/hwid`), the bridge stores it as `info.hw_id`.
