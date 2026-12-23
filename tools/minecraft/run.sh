#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Boot OrientOS in QEMU and run the window probe on what Minecraft ships (Java runtime, LWJGL, SDL3).
#   /root/jarvis/bin/heavy bash tools/minecraft/run.sh <workdir> [outdir]
# <workdir> keeps the downloads and the guest root between runs; it must stay outside the repository.
# Env: KERNEL=<k0.img> to skip the kernel build.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/minecraft
WD=$(realpath -m "${1:?workdir}")
OUT=$(realpath -m "${2:-$WD/out}")
ALPINE=${ALPINE_ROOTFS:-/root/fremdquellen/alpine-minirootfs-3.24.2-x86_64.tar.gz}
CACHE=${MC_CACHE:-$HOME/.cache/osum-runtime-glibc}
mkdir -p "$WD" "$OUT"
fail() { echo "MINECRAFT FAIL: $*"; exit 1; }

python3 -I $HERE/fetch_mojang.py "$WD/mojang" || fail "download from Mojang"
rm -rf "$WD/root" && mkdir -p "$WD/root/opt/probe/classes" "$WD/root/opt/probe/lc/java"
tar -xzf "$ALPINE" -C "$WD/root" || fail "alpine root"
python3 -I $HERE/glibc_tree.py "$WD/root" --cache "$CACHE" > "$OUT/tree.log" 2>&1 || fail "glibc tree (see $OUT/tree.log)"
cp -a "$WD/mojang/jre" "$WD/mojang/libraries" "$WD/root/opt/probe/"
CP=$(printf '%s:' "$WD"/mojang/libraries/*.jar)
javac --release 17 -cp "$CP" -d "$WD/root/opt/probe/classes" $HERE/WindowProbe.java || fail "javac"
javac --release 17 -d "$WD/root/opt/probe/lc/java" tools/linuxapps/linuxcompat/Compat.java || fail "javac Compat"
# the same Java probe lines as the musl run, so both libcs are judged by one list
{ echo 'LC=/opt/probe/lc'; grep -E '^(JAVA=|APP_TMO=|t java-)' tools/linuxapps/guest-linuxcompat.sh; } > "$OUT/java-probes.sh"
python3 -I tools/linuxapps/mkroot.py "$WD/root" "$WD/spec.txt" --base \
    --tree /usr --tree /lib64 --tree /opt --tree /etc > "$OUT/mkroot.log" 2>&1 || fail "mkroot"

rm -f "$OUT/run/ser.txt" "$OUT"/*.ppm
bash $HERE/watch.sh "$OUT/run" "$OUT" &
WATCHER=$!
trap 'kill "$WATCHER" 2>/dev/null' EXIT
EXTRA="/etc/probe.sh=$PWD/$HERE/guest.sh@755 /etc/apps-lib.sh=$PWD/tools/linuxapps/apps-lib.sh@644 /etc/java-probes.sh=$OUT/java-probes.sh@644" SPEC="$WD/spec.txt" GUI=1 GUI_EXTRA="settingsd apprights orientbus" \
    BLOCKS=${BLOCKS:-2400000} INODES=${INODES:-40000} TMO=${TMO:-3600} MEM=${MEM:-3072} DONE=FX-END \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" $HERE/guest-boot.sh "$OUT/run" > "$OUT/run.log" 2>&1
grep -aE '^(PROBE|APPS-RESULT|APPS-OUT)' "$OUT/run/ser.clean"
python3 -I $HERE/judge.py "$OUT/window.ppm" || fail "window colours not on screen"
for want in "PROBE window ok" "PROBE sound ok" "PROBE input keys=[1-9]"; do
    grep -aq "$want" "$OUT/run/ser.clean" || fail "missing: $want"
done
green=$(grep -ac '^APPS-RESULT java-.* ok' "$OUT/run/ser.clean")
want=$(grep -c '^t java-' "$OUT/java-probes.sh")
[ "$green" = "$want" ] || fail "java probes on glibc: $green of $want green"
echo "MINECRAFT PASS: window probe, $green java probes"
