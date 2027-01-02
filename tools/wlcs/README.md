# tools/wlcs

The Wayland Conformance Test Suite (github.com/canonical/wlcs, pinned in `build-in-container.sh`) against `wayd` in the
booted system (gate `wlcs`, start through `/root/jarvis/bin/heavy`).

- `run.sh` -- entry point: build, guest image, boot, verdict. `WLCS_LIST=<file>` runs only the named cases.
- `build.sh`, `build-in-container.sh` -- WLCS and the integration module, built in `debian:trixie` (the release of the
  guest's glibc runtime), cached under `/root/.cache/osum-wlcs` by content.
- `integration/` -- the module WLCS loads: client socket, window placement (`osum_test_control_v1`, answered by
  `kernel/user/wayd/wd_testctl.fi` only when `/etc/wayd-test-control` exists), pointer and keys through the kernel's
  input injection. No touch: the kernel cannot inject it.
- `tree.py`, `guest/boot.sh` -- guest files; every case runs in its own process.
- `verdict.py`, `expected.tsv` -- the gate is red when a case fails that is not listed as red there.

Known flakiness: popup placement cases are probed with injected pointer moves and can fail on a loaded host.
