# tools/qa/hw_walk/soak

Freeze evidence for a device that hangs after hours (HP black screen + fan at max, 16.12.).
The klog is saved and block-flushed by `klogd` every 5 s, but the kernel itself only logs
rarely (`beam: live` every 300 s), so the last klog line says little about the moment of the
freeze. A RAM crash band (`kernel/diag/crash.fi`) does not survive the 30 s power reset the
freeze needs, so the evidence has to be on disk.

- `soak.sh ROUNDS INTERVAL_S TAG`: runs ON the device (busybox sh). Per round three `klog -a`
  lines (`soak1` load/temperature/Wi-Fi phase, `soak2` vblank/flip/blit hangs+resets+strikes,
  `soak3` blit submits and compositor counters), then `klog -x` (save + block flush). A
  message is cut at 95 characters by `KL_WRITE`, hence the split.
- `read_soak.py [--device ID] [--file klog.1] [--last N]`: prints the start line and the last
  N soak lines of a klog file over the bridge. After a freeze the previous boot is `klog.1`.

Start on the HP (bridge jobs are limited to 6 words and a foreground run can hit the 150 s
timeout, so use a background starter):

1. `remote_write` `soak.sh` to `/tmp/soak.sh` and a one-line `/tmp/soakbg.sh`:
   `/bin/busybox sh /tmp/soak.sh 1440 15 comp > /tmp/soak.out 2>&1 &`
2. `remote_shell` `/bin/busybox sh /tmp/soakbg.sh`

The soak does not survive a reboot. Compare runs by the `words=` field of the start line
(`intelgpucomp` present or not; change words with `gpu_trial.py --device hp words ...`).
