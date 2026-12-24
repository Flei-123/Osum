#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Boot OrientOS in QEMU and run the window probe on what Minecraft ships (Java runtime, LWJGL, SDL3).
#   /root/jarvis/bin/heavy bash tools/minecraft/run.sh <workdir> [outdir]
# <workdir> keeps the downloads and the guest root between runs; it must stay outside the repository.
# Env: KERNEL=<k0.img> to skip the kernel build.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/minecraft
. tools/lib/summary.sh
. tools/lib/firnenv.sh
. tools/pulse/build.sh
summary_begin MINECRAFT
export FIRNLIB="$PWD/lib"
: "${1:?workdir}"
WD=$(realpath -m "$1")
OUT=$(realpath -m "${2:-$WD/out}")
ALPINE=${ALPINE_ROOTFS:-/root/fremdquellen/alpine-minirootfs-3.24.2-x86_64.tar.gz}
CACHE=${MC_CACHE:-$HOME/.cache/osum-runtime-glibc}
mkdir -p "$WD" "$OUT"
die() { echo "  FAIL  $*"; summary_emit 0 1; exit 1; }

python3 -I $HERE/fetch_mojang.py "$WD/mojang" || die "download from Mojang"
rm -rf "$WD/root" "$WD/glibc" && mkdir -p "$WD/root/opt/probe/classes" "$WD/root/opt/probe/lc/java"
tar -xzf "$ALPINE" -C "$WD/root" || die "alpine root"
# built apart and laid over: the tree build prunes /var and friends, which the Alpine root needs
python3 -I tools/foreignapps/runtime/tree.py "$WD/glibc" --seeds $HERE/gl-seeds.tsv --cache "$CACHE" > "$OUT/tree.log" 2>&1 || die "glibc tree (see $OUT/tree.log)"
cp -a -n "$WD/glibc/." "$WD/root/" || die "glibc overlay"
cp -a "$WD/mojang/jre" "$WD/mojang/libraries" "$WD/root/opt/probe/"
CP=$(printf '%s:' "$WD"/mojang/libraries/*.jar)
javac --release 17 -cp "$CP" -d "$WD/root/opt/probe/classes" $HERE/WindowProbe.java || die "javac"
javac --release 17 -d "$WD/root/opt/probe/lc/java" tools/linuxapps/linuxcompat/Compat.java || die "javac Compat"
# the same Java probe lines as the musl run, so both libcs are judged by one list
{ echo 'LC=/opt/probe/lc'; grep -E '^(JAVA=|APP_TMO=|t java-)' tools/linuxapps/guest-linuxcompat.sh; } > "$OUT/java-probes.sh"
build_pulsed "$OUT/pulsed" "$OUT/pulsed.log" || die "build pulsed (see $OUT/pulsed.log)"
python3 -I tools/linuxapps/mkroot.py "$WD/root" "$WD/spec.txt" --base \
    --tree /usr --tree /lib64 --tree /opt --tree /etc > "$OUT/mkroot.log" 2>&1 || die "mkroot"

rm -f "$OUT/run/ser.txt" "$OUT"/*.ppm
bash $HERE/watch.sh "$OUT/run" "$OUT" &
WATCHER=$!
trap 'kill "$WATCHER" 2>/dev/null' EXIT
EXTRA="/bin/pulsed=$OUT/pulsed@755 /etc/probe.sh=$PWD/$HERE/guest.sh@755 /etc/apps-lib.sh=$PWD/tools/linuxapps/apps-lib.sh@644 /etc/java-probes.sh=$OUT/java-probes.sh@644" SPEC="$WD/spec.txt" GUI=1 GUI_EXTRA="settingsd apprights orientbus" \
    BLOCKS=${BLOCKS:-2400000} INODES=${INODES:-40000} TMO=${TMO:-3600} MEM=${MEM:-3072} DONE=FX-END \
    QEMU_EXTRA="-audiodev wav,id=snd0,path=$OUT/capture.wav -device intel-hda -device hda-duplex,audiodev=snd0" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus audio nosounds script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" $HERE/guest-boot.sh "$OUT/run" > "$OUT/run.log" 2>&1
grep -aE '^(PROBE|APPS-RESULT|APPS-OUT)' "$OUT/run/ser.clean"
python3 -I $HERE/judge.py "$OUT/run/ser.clean" "$OUT/window.ppm" "$OUT/java-probes.sh" $HERE/expected-red.txt || die "verdict"
summary_emit 1 0
