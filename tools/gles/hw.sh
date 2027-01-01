#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gles/hw.sh DEVICE [EVERY] -- the conformance cases of the gate on the GPU of an OrientOS device over the bridge: every EVERYth, default 1 = all.
#   Exit 1 when a case fails, crashes or is missing for a reason that is not in not-offered.txt. hw-known.txt: cases that Mesa
#   fails on an Intel GPU of generation 9 as well (level of detail of volumes). All 62000 take about 20 minutes.
#   CASES: a file with other groups than functional.txt, also khronos.txt. ONLY=gpu: what the GPU path cannot do yet fails instead of going to the CPU. DEQP_BUILD: the suite for musl (tools/mesa/deqp-build.sh).
#   The suite stays on the device, the first copy takes ten minutes. Nothing else may use the GPU of the device meanwhile.
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE=${1:?device}
EVERY=${2:-1}
CASES=${CASES:-$PWD/tools/gles/functional.txt}
SUITE=${DEQP_BUILD:-/root/deqp-out}/deqp
. tools/vulkan/hw.sh
ON_DEVICE=/tmp/gles
MOST_MINUTES=90
hw_online
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT

script() { # <text> <seconds>: runs on the device
    printf '%s\n' "$1" > "$D/script"
    hw_push "$D/script" "$ON_DEVICE.sh"
    hw_run "/bin/busybox sh $ON_DEVICE.sh" "$2"
}

lists() { # cases.gles2, cases.gles3, cases.gles31 and cases.khronos
    python3 -I - "$PWD" "$CASES" "$EVERY" "$1" <<'PYTHON'
import sys
root, groups, every, folder = sys.argv[1:]
sys.path.insert(0, root + "/tools/gpuref")
import gles
names = gles.cases_of(groups)[::int(every)]
def suite(name):
    api = gles.api_of(name)
    return "khronos" if api.startswith("khr-") else api
for part in ("gles2", "gles3", "gles31", "khronos"):
    with open(f"{folder}/cases.{part}", "w") as out:
        out.writelines(name + "\n" for name in names if suite(name) == part)
PYTHON
}

pack() { # <part>: its program and what that reads, without the leftovers of the build
    if [ "$1" != khronos ]; then tar -C "$SUITE" -cJf "$D/suite" "deqp-$1" "$1"; return; fi
    tar -C "$SUITE" --exclude=CMakeFiles --exclude='*.a' --exclude='*.cmake' --exclude=mustpass -cJf "$D/suite" glcts.d/{glcts,gl_cts,gles2,gles3,gles31,gles32}
}

mkdir "$D/round"
lists "$D/round"
for part in gles2 gles3 gles31 khronos; do
    [ -s "$D/round/cases.$part" ] || continue
    program=deqp-$part
    [ $part != khronos ] || program=glcts.d/glcts
    hw_has "$ON_DEVICE.suite/$program" && continue
    pack $part
    hw_push "$D/suite" "$ON_DEVICE.txz"
    script "cd /tmp; B=/bin/busybox; \$B mkdir -p $ON_DEVICE.suite; \$B xz -dc $ON_DEVICE.txz > $ON_DEVICE.tar; cd $ON_DEVICE.suite && \$B tar -xf $ON_DEVICE.tar; \$B rm $ON_DEVICE.txz $ON_DEVICE.tar" 60
done
cp tools/gles/hwround.sh "$D/round/"
hw_build lib/gles/libgles.fi "$D/round/libEGL.so.1"
# links, not copies: each copy would be a library with a state of its own
for name in libEGL.so libGLESv2.so libGLESv2.so.2; do ln -s libEGL.so.1 "$D/round/$name"; done
tar -C "$D/round" --format=ustar -czf "$D/round.tgz" .
hw_push "$D/round.tgz" "$ON_DEVICE.tgz"
script "B=/bin/busybox; \$B rm -rf $ON_DEVICE.round; \$B mkdir $ON_DEVICE.round; cd $ON_DEVICE.round && \$B tar -xzf $ON_DEVICE.tgz
cd $ON_DEVICE.suite; ( \$B sh $ON_DEVICE.round/hwround.sh $ON_DEVICE.round $ON_DEVICE.round/cases ${ONLY:-} > $ON_DEVICE.round/log 2>&1 ) &" 60

minutes=0
until hw_run "/bin/cat $ON_DEVICE.round/log" 20 | grep -q '^ROUND DONE'; do
    [ $minutes -lt $MOST_MINUTES ] || { echo "the round does not end"; exit 1; }
    sleep 60; minutes=$((minutes+1))
done
script "cd $ON_DEVICE.round; cat cases.*.results | awk -F'\t' '{ n[\$1]++ } \$1 == \"NotSupported\" { why[\$3]++ } \$1 !~ /^(Pass|NotSupported|QualityWarning|CompatibilityWarning|Waiver)\$/ { print \"WRONG \" \$0 } END { for (k in n) print \"TOTAL\", k, n[k]; for (k in why) print \"REASON\", k }'
/bin/busybox rm -r $ON_DEVICE.round $ON_DEVICE.tgz $ON_DEVICE.sh" 60 > "$D/answer"
grep -q '^TOTAL' "$D/answer" || { cat "$D/answer"; exit 1; }
grep '^TOTAL' "$D/answer"
grep '^WRONG' "$D/answer" | grep -vwFf tools/gles/hw-known.txt > "$D/wrong" || true
grep '^REASON' "$D/answer" | grep -vFf tools/gles/not-offered.txt | sed 's/^REASON/WRONG not offered:/' >> "$D/wrong" || true
cat "$D/wrong"
[ ! -s "$D/wrong" ]
