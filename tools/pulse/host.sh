#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Protocol test of the sound server without QEMU: /bin/pulsed with a fake mixer (tools/pulse/host/paaudio.fi) and
# real libpulse clients of Debian, all inside one bubblewrap sandbox. Seconds instead of a boot.
#   bash tools/pulse/host.sh <workdir>
# <workdir> keeps the downloads between runs and must stay outside the repository. Needs network on the first run.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/pulse
. tools/lib/firnenv.sh
. tools/lib/summary.sh
summary_begin PULSEHOST
export FIRNLIB="$PWD/lib"
: "${1:?workdir}"
WD=$(realpath -m "$1")
CACHE=${PULSE_CACHE:-$HOME/.cache/osum-runtime-glibc}
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
mkdir -p "$WD"
pass=0; fail=0
ck() { if [ "$1" -eq 0 ]; then pass=$((pass + 1)); echo "  ok   $2"; else fail=$((fail + 1)); echo "  FAIL $2"; fi; }
die() { echo "  FAIL  $*"; summary_emit "$pass" $((fail + 1)); exit 1; }

# the tree is kept: it only changes with the lock or the seeds
stamp=$(cat tools/foreignapps/runtime/*.lock tools/foreignapps/runtime/post.py $HERE/test-seeds.tsv $HERE/host/seeds.tsv | sha256sum | cut -c1-16)
if [ ! -f "$WD/host-root-$stamp/.ready" ]; then
    # built under a private name, so that an interrupted or parallel run never leaves half a tree
    part="$WD/part.$$"
    python3 -I tools/foreignapps/runtime/tree.py "$part" --seeds $HERE/test-seeds.tsv --seeds $HERE/host/seeds.tsv \
        --cache "$CACHE" > "$D/tree.log" 2>&1 || { rm -rf "$part"; tail -20 "$D/tree.log"; die "glibc tree"; }
    touch "$part/.ready"
    rm -rf "$WD"/host-root-*
    mv "$part" "$WD/host-root-$stamp"
fi
ROOTFS="$WD/host-root-$stamp"
mkdir -p "$D/app" "$D/io/fake"
cp -r kernel/app/pulsed.fi kernel/app/pulsed "$D/app/"
cp $HERE/host/paaudio.fi "$D/app/pulsed/paaudio.fi"
$FIRNC --profile=app "$D/app/pulsed.fi" -o "$D/io/pulsed" > "$D/build.log" 2>&1 || { grep -v '^warning' "$D/build.log" | head -20; die "build pulsed"; }
python3 -I $HERE/tones.py make "$D/io" || die "tone files"
cp $HERE/host/clients.sh "$D/io/"
gcc -O2 -Wall -o "$D/io/sdlplay" $HERE/sdlplay.c -ldl -lm || die "sdlplay"
timeout 600 bwrap --ro-bind "$ROOTFS/usr" /usr --ro-bind "$ROOTFS/etc" /etc --symlink usr/lib /lib \
    --symlink usr/lib64 /lib64 --symlink usr/bin /bin --proc /proc --dev /dev --tmpfs /run --dir /var \
    --symlink /run /var/run --tmpfs /tmp --bind "$D/io" /io --bind "$D/io/fake" /tmp/fake --unshare-all --die-with-parent \
    sh /io/clients.sh > "$D/clients.log" 2>&1
grep -v '^ ' "$D/clients.log" | head -200
[ -n "${KEEP_LOG:-}" ] && cp "$D/clients.log" "$D/io/fake/events" "$(dirname "$KEEP_LOG")/" 2>/dev/null
python3 -I $HERE/host/judge.py "$D/clients.log" "$D/io" > "$D/judge.txt"
cat "$D/judge.txt"
pass=$(grep -c '^  ok ' "$D/judge.txt"); fail=$(grep -c '^  FAIL ' "$D/judge.txt")
summary_emit "$pass" "$fail" 21
[ "$fail" -eq 0 ]
