# coldstart

Firefox cold start of OrientOS kernels against Linux on the same host, Firefox files and NVMe disk, alternating runs.

- `FXWD=<prep-firefox workdir> run.sh <work> <rounds> <kernel.img>...` is the entry point; `report.py` prints median,
  min and max of times and disk requests (also usable alone on `<work>/runs`).
- `guest.sh` runs unchanged in both guests; `watch.py` samples QEMU's disk counters at its serial markers.
- Times depend on host load, so compare only runs of one series. The gate on request counts is `tools/faultread`.
