# tools/sysext-host

Host gate for `lib/sysext` (no QEMU, seconds): `bash tools/sysext-host/run.sh`.

- `host.fi` -- the checks (decision order, defaults never silent, confirm/remove callers, limits, uninstall/revoke, file round trip, audit forging).
- `run.sh` -- builds and runs it, compiles the libs in profile kernel, runs 13 mutations (each must turn the test red) and the doc drift guard.
- `areas.py` -- generates the settings-area table of `docs/SYSTEM-EXTENSIONS.md` from `etc/settings.schema`.

Related: `tools/apprights-host` (grant table and the four extension rights).
