#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# QEMU gate for foreign apps: a REAL Debian package (galculator .deb) -> converter -> opk -> staged by
# the real lxapp together with runtime-glibc-debian13 -> window -> uninstall -> nothing left.
#   FA_WORKDIR   Alpine GUI base from tools/linuxapps (default /root/abbilder/lapps)
#   FA_DEB       the .deb (default: fetched from deb.debian.org)
#   FA_RUNTIME_DIR  a directory with a built runtime (default: built now, ~1 min)
#   FA_OUT       output dir (kept: serial log, screenshots); default: a temp dir that is removed
#   Run it through /root/jarvis/bin/heavy.
set -uo pipefail
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
export FIRNLIB="$ROOT/lib"
WD=${FA_WORKDIR:-/root/abbilder/lapps}
T=$(mktemp -d); OUT=${FA_OUT:-$T/out}; mkdir -p "$OUT"
trap '[ -n "${FA_OUT:-}" ] && [ -n "${FA_KEEP_TMP:-}" ] || rm -rf "$T"' EXIT
pass=0; fail=0
ok() { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }
[ -r "$WD/run/spec.txt" ] || { echo "FAQEMU: skipped, no Alpine GUI base in $WD"; exit 0; }
command -v qemu-system-x86_64 > /dev/null 2>&1 || { echo "FAQEMU: skipped, qemu is missing"; exit 0; }
OPK=$(python3 -I tools/lib/opkpfad.py)
DEB=${FA_DEB:-}
if [ -z "$DEB" ]; then
    DEB="$T/galculator_2.1.4-1.2_amd64.deb"
    curl -sS -m 120 -fL -o "$DEB" https://deb.debian.org/debian/pool/main/g/galculator/galculator_2.1.4-1.2_amd64.deb || { echo "FAQEMU: cannot fetch the deb"; exit 1; }
fi

echo "== 1. host: convert + runtime =="
bash tools/build-kernel.sh "$OUT/k0.img" --stufe 0 > "$OUT/kernel.log" 2>&1 && ok "kernel builds" || { bad "kernel build"; tail -5 "$OUT/kernel.log"; exit 1; }
mkdir -p "$T/bin"
bash tools/sync/build.sh "$T/bin" 0 lxapp > "$T/lxapp.log" 2>&1 && ok "lxapp builds" || { bad "lxapp build"; tail -5 "$T/lxapp.log"; exit 1; }
python3 -I tools/foreignapps/foreignapp.py convert "$DEB" --out "$T/conv" --launcher "$T/bin/lxapp.elf" > "$T/conv.txt" 2>&1 && ok "converter: deb -> opk" || { bad "converter"; tail -8 "$T/conv.txt"; exit 1; }
grep -q '"runtime-glibc-debian13"' "$T/conv.txt" && ok "plan names runtime-glibc-debian13" || bad "plan has no runtime"
RTDIR=${FA_RUNTIME_DIR:-$T/rt}
if [ ! -f "$RTDIR/runtime-glibc-debian13-1.opk" ]; then
    python3 -I tools/foreignapps/runtime/mkruntime.py build --out "$RTDIR" --launcher "$T/bin/lxapp.elf" --cache "${FA_CACHE:-$HOME/.cache/osum-runtime-glibc/debs}" > "$T/rt.txt" 2>&1 \
        && ok "runtime builds: $(grep '^runtime:' "$T/rt.txt")" || { bad "runtime build"; tail -5 "$T/rt.txt"; exit 1; }
fi
mkdir "$T/proot"
for pkg in "$RTDIR/runtime-glibc-debian13-1.opk" "$T/conv/galculator-2.opk"; do
    python3 -I "$OPK" installieren --wurzel "$T/proot" "$pkg" > "$T/inst.txt" 2>&1 && ok "opk installs $(basename "$pkg") into a host root" || { bad "opk install $pkg"; tail -3 "$T/inst.txt"; }
done

echo "== 2. guest image =="
EXTRA="/apps/@755 /usr/share/lx/@755 /etc/fa.sh=$ROOT/tools/foreignapps/qemu/guest.sh@755"
for name in runtime-glibc-debian13 galculator; do
    EXTRA="$EXTRA /apps/$name.osp/@755"
    for f in lx.app lx.manifest lx.files; do EXTRA="$EXTRA /apps/$name.osp/$f=$(realpath "$T/proot/apps/$name.osp/$f")@644"; done
    for part in "$RTDIR"/$name.tar.part* "$T"/conv/$name.tar.part*; do
        [ -f "$part" ] && EXTRA="$EXTRA /usr/share/lx/$name.tar.${part##*.}=$part@644"
    done
done
cp tools/foreignapps/qemu/boot.sh "$OUT/boot.sh"
SPEC="$WD/run/spec.txt" DRIVE=${DRIVE:-ahci} GUI=1 GUI_EXTRA="lxapp tar rm mkdir" DONE=FA-END BLOCKS=${BLOCKS:-3000000} INODES=${INODES:-40000} TMO=${TMO:-4200} MEM=3072 \
    EXTRA="$EXTRA" KERNEL="$OUT/k0.img" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" "$OUT/boot.sh" "$OUT/run" > "$OUT/run.log" 2>&1 &
RUNPID=$!
SOCK="$OUT/run/mon.sock"
mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }
until grep -qaF "FA shot" "$OUT/run/ser.txt" 2>/dev/null || ! kill -0 "$RUNPID" 2>/dev/null; do sleep 2; done
mon "screendump $OUT/window.ppm"
wait "$RUNPID"
S="$OUT/run/ser.clean"
[ -s "$S" ] || { bad "no serial log"; tail -5 "$OUT/run.log"; }

echo "== 3. verdict =="
grep -qa "^FA end" "$S" && ok "guest script ran to the end" || bad "guest script did not finish"
grep -qa "^FA noruntime: lx: runtime not installed: runtime-glibc-debian13" "$S" && ok "counter-proof: without the runtime the app says which runtime is missing" || bad "counter-proof message missing: $(grep -a '^FA noruntime' "$S")"
grep -qa "^FA app-installed" "$S" && ok "app payload staged by lxapp" || bad "app install"
grep -qa "^FA runtime-installed" "$S" && ok "runtime payload staged by lxapp" || bad "runtime install"
grep -qa "^FA loader: /lib64/ld-linux-x86-64.so.2" "$S" && ok "glibc loader is in place" || bad "loader missing"
grep -qa "^FA withruntime: lx: no desktop session" "$S" && ok "with the runtime the needs= check passes (next refusal is the session)" || bad "needs= check: $(grep -a '^FA withruntime' "$S")"
grep -qa "wayd: window c=" "$S" && ok "a window was created (wayd log)" || bad "no wayd window line"
grep -qa "^FA alive" "$S" && ok "galculator is still running after the paint wait" || bad "galculator exited: $(grep -a '^FA exited' "$S") $(grep -a '^FA log' "$S" | cut -c1-300)"
grep -qa "^FA left=0" "$S" && ok "uninstall: no listed file is left" || bad "uninstall left files: $(grep -a '^FA left' "$S")"
if [ -f "$OUT/window.ppm" ]; then
    python3 -I - "$OUT/window.ppm" "$OUT/window.png" > "$OUT/pixels.txt" <<'PY' && cat "$OUT/pixels.txt" && grep -q "distinct_colors=[0-9][0-9]" "$OUT/pixels.txt" && ok "screenshot is not blank" || bad "screenshot is blank"
import sys
from PIL import Image
img = Image.open(sys.argv[1]).convert("RGB")
img.save(sys.argv[2])
print("size=%dx%d distinct_colors=%d" % (img.size[0], img.size[1], len(set(img.getdata()))))
PY
else
    bad "no screenshot"
fi
echo "FAQEMU: $pass ok, $fail fail"
[ "$fail" -eq 0 ] || { echo "-- guest FA lines --"; grep -a "^FA" "$S" | cut -c1-300; }
[ "$fail" -eq 0 ]
