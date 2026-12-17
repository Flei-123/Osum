# tools/netcheck

QEMU gate for `kernel/app/netcheck.fi` (probe stages, heal ladder, publish, stale-bridge heal).

- Entry point: `bash tools/netcheck/run.sh [case...]` (heavy: builds a kernel, runs one QEMU per case against `tools/pinggw/peer.py`).
- Cases: `ok nogw busy nodns noinet noicmp flap quiet stale stalelimit`.
- `stale`/`stalelimit` (r1904): image carries a "fresh" `/var/jarvis/alive` and an old `/var/jarvis/bridge-live`; `netcheck -s 2` must heal, the default 300 s limit must not.
- `shots.sh`: screenshots of the tray state for the same cases.
