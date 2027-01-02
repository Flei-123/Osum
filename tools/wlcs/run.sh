#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlcs/run.sh -- the Wayland Conformance Test Suite against wayd in the booted system.
#   /root/jarvis/bin/heavy bash tools/wlcs/run.sh [<workdir outside the repo>]
# Needs docker (builds WLCS once, cached) and network. Env: KERNEL=<k0.img> to skip the kernel build,
# WLCS_LIST=<file with one test name per line> to run only those.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
HERE=tools/wlcs
. tools/lib/firnenv.sh
. tools/lib/summary.sh
summary_begin WLCS
if [ -n "${1:-}" ]; then
    WD=$(realpath -m "$1")
else
    WD=$(mktemp -d)
    trap 'rm -rf "$WD"' EXIT
fi
OUT=$WD/out
ALPINE=${ALPINE_ROOTFS:-/root/fremdquellen/alpine-minirootfs-3.24.2-x86_64.tar.gz}
die() { echo "  FAIL  $*"; summary_emit 0 1; exit 1; }
rm -rf "$OUT" "$WD/root" "$WD/tree"
mkdir -p "$OUT/run" "$WD/root"

BUILT=$(bash $HERE/build.sh 2> "$OUT/build.log") || { tail -20 "$OUT/build.log"; die "wlcs build"; }
python3 -I $HERE/tree.py "$WD/tree" --wlcs "$BUILT" > "$OUT/tree.log" 2>&1 || { tail -10 "$OUT/tree.log"; die "guest tree"; }
tar -xzf "$ALPINE" -C "$WD/root" || die "alpine root"
cp -a -n "$WD/tree/." "$WD/root/" || die "runtime overlay"
python3 -I tools/linuxapps/mkroot.py "$WD/root" "$WD/spec.txt" --base \
    --tree /usr --tree /lib64 --tree /etc > "$OUT/mkroot.log" 2>&1 || die "mkroot"

printf 'on\n' > "$OUT/testctl"
: > "$OUT/list"
[ -z "${WLCS_LIST:-}" ] || cp "$WLCS_LIST" "$OUT/list"
EXTRA="/etc/wayd-test-control=$OUT/testctl@644 /etc/wlcs.list=$OUT/list@644"
EXTRA="$EXTRA" SPEC="$WD/spec.txt" GUI=1 DONE=FX-END BLOCKS=${BLOCKS:-900000} TMO=${TMO:-5400} MEM=${MEM:-2048} \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" $HERE/guest/boot.sh "$OUT/run" > "$OUT/run.log" 2>&1
S=$OUT/run/ser.clean
[ -s "$S" ] || { tail -10 "$OUT/run.log"; die "no serial log"; }

read -r pass fail < <(python3 -I $HERE/verdict.py "$S" $HERE/expected.tsv --report "$OUT/result.tsv" | tee "$OUT/verdict.txt" | tail -1)
head -n -1 "$OUT/verdict.txt"
summary_emit "${pass:-0}" "${fail:-1}"
[ "${fail:-1}" -eq 0 ]
