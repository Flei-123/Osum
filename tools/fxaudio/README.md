# fxaudio: does Firefox make sound on the device path?

`run.sh <workdir>` (heavy; workdir from `tools/linuxapps/prep-firefox.sh`, which must be current: it needs `libpulse`).
Firefox is started as on a device (`xfx start` as root, session owner uid 1000, wayd) and plays two clips through MediaSource.

| file | job |
|---|---|
| `run.sh` | builds the guest, runs it with and without `pulsed`, checks serial log and HDA capture |
| `guest.sh` | Osum-sh script inside QEMU |
| `mkpage.py` | HTML page with the two embedded clips |
| `mixwatch.c` | reports the kernel mixer streams |
| `wavtone.py` | finds the 440 Hz tone in the capture |

Knobs: `KERNEL=`, `KEEP_SERIAL=<file>`, `FXA_NO_COUNTER=1`, `FXA_WATCH_S`, `FXA_SETTLE_S`.
