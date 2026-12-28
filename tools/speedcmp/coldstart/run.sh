#!/usr/bin/env bash
# Cold start of Firefox: OrientOS kernels against Linux, alternating, on the same host, Firefox files and NVMe disk.
# usage: FXWD=<prep-firefox workdir> run.sh <work> <rounds> <kernel.img>...
# Env: SMP (4), MEM (3072), DRIVE_OPTS (default ",cache=none": every guest read reaches the host disk).
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${1:?work directory}
ROUNDS=${2:?rounds}
shift 2
KERNELS=("$@")
[ ${#KERNELS[@]} -gt 0 ] || { echo "usage: run.sh <work> <rounds> <kernel.img>..." >&2; exit 2; }
export SMP=${SMP:-4} DRIVE_OPTS=${DRIVE_OPTS-,cache=none}
mkdir -p "$WORK"
bash "$HERE/linux-image.sh" "$WORK" "${FXWD:?Firefox workdir}" || exit 1

for round in $(seq 1 "$ROUNDS"); do
    bash "$HERE/linux.sh" "$WORK" "$WORK/runs/linux/$round"
    for kernel in "${KERNELS[@]}"; do
        name=$(basename "$kernel" .img)
        bash "$HERE/osum.sh" "$WORK" "$kernel" "$WORK/runs/$name/$round"
    done
    echo "round $round done, load $(cut -d' ' -f1 /proc/loadavg)"
done
python3 -I "$HERE/report.py" "$WORK/runs"
