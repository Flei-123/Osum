# tools/storebig

Gate `storebig` (r2198, a Surface froze while the store unpacked Firefox): installs a synthetic Firefox-sized
package (420 MiB, 3000 files) through `stored` and `xfx` on four cores and an AHCI disk, and fails if the guest
stops answering polls for more than `MAX_GAP_S` seconds.

- Run: `/root/jarvis/bin/heavy bash tools/storebig/run.sh`
- Files: `run.sh` (build, feed, boot, verdict), `guest.sh` (in-guest poll loop), `mkpayload.py`, `gaps.py`.
- Knobs: `BIG_MIB`, `BIG_FILES`, `RAM_MIB`, `CORES`, `BPS` (disk throttle), `STOREBIG_KEEP=<dir>`.
- Found with it: a large write came back short when the journal transaction ran full (`ofsj.STEP_RESERVE`).
- Not covered: the desktop compositor, NVMe and the i915 driver; the freeze on the Surface was not reproduced
  here as of the date of the report that introduced the gate.
