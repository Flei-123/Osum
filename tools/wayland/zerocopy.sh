#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/zerocopy.sh -- what one wl_surface.commit costs between wayd and the scan-out, and the savings on it.
#
#   /root/jarvis/bin/heavy bash tools/wayland/zerocopy.sh [<work dir>]
#   ZC_MEASURE=1  only print the numbers (baseline of a tree without the savings), no verdicts
#   ZC_LARGE=1    a 1824x1000 window on a 1920x1080 screen (measurement of large frames)
#
# wlzc (libwayland client) commits 100 full, 100 small and 100 scattered-damage frames and prints /proc/frames before and
# after each phase (frames.blit.* = WM_BLIT copies and composes, frames.comp.* = the compositor). zcstat.py turns the
# differences into per-commit figures and checks them:
#   - copied pixels per commit follow the damage rectangles (full / 32x32 / three 16x16)
#   - one compose per commit, however many rectangles the commit copied
#   - frame callbacks arrive at the 60 Hz vblank pace, none while the window is minimized
#   - an ARGB layer with rounded corners leaves as row blocks
# Counter-proofs: the same client against a wayd with the savings patched back (USRC copy, tools/wayland/zcmutant.sh)
# and against the kernel word `nocull`; the matching checks must go red.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
note(){ printf '        %s\n' "$1"; }
finish() { echo "WL-ZEROCOPY: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

TMPD=${1:-$(mktemp -d)}
[ -n "${1:-}" ] || trap 'rm -rf "$TMPD"' EXIT
mkdir -p "$TMPD/bin"
WLB=${WLBUILD:-/root/wl-build}
PROGS="sh sleep echo cat ls wayd"
KERNEL_WORDS="gfx disp wm wmdauer wmshell osum vfs bus"
CLIENT_SIZE=()
VIDEO=(-vga std)
GUEST_MB=768
if [ -n "${ZC_LARGE:-}" ]; then
    CLIENT_SIZE=(-DWIDTH=1824 -DHEIGHT=1000)
    VIDEO=(-vga none -device "VGA,edid=on,xres=1920,yres=1080,vgamem_mb=32")
    GUEST_MB=1536
fi

echo "== 1. build =="
. tools/lib/firnenv.sh
. tools/lib/summary.sh
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 && ok "firnc0 builds $(echo $PROGS | wc -w) programs" || { bad "the programs do not build"; tail -10 "$TMPD/b.txt" | sed 's/^/        /'; finish; }
./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1 && ok "the kernel builds" || { bad "the kernel does not build"; tail -5 "$TMPD/k.txt" | sed 's/^/        /'; finish; }
if musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
        -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -o "$TMPD/wlzc" \
        "${CLIENT_SIZE[@]}" tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wlzc.c \
        "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" -L"$WLB/musl-root/lib" -lwayland-client -lffi 2>"$TMPD/wl.txt"; then
    ok "wlzc builds (libwayland-client, static musl)"
else
    bad "wlzc does not build (needs $WLB)"; head -5 "$TMPD/wl.txt" | sed 's/^/        /'; finish
fi

cat > "$TMPD/g.sh" <<'EOS'
wayd /tmp/wayland-0 2000000000 &
sleep 2
wlzc /tmp/wayland-0 &
sleep 900
echo ==FERTIG==
EOS

# run_guest <tag> <wayd elf> <extra kernel words>: boots, waits for wlzc, leaves $TMPD/<tag>.ser
run_guest() {
    local tag=$1 wayd=$2 words=${3:-}
    local A=(build "$TMPD/$tag.img" 32768 /lib/ /proc/ "/lib/mono.ttf=assets/osum-mono.ttf"
        "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/ /var/ /var/log/ /etc/ /usr/ /usr/share/ /usr/share/wayd/
        "/bin/wlzc=$TMPD/wlzc" "/t/g.sh=$TMPD/g.sh")
    [ -f assets/osum-icons.ttf ] && A+=("/lib/icons.ttf=assets/osum-icons.ttf")
    [ -f assets/osum-sans-bold.ttf ] && A+=("/lib/bold.ttf=assets/osum-sans-bold.ttf")
    local p
    for p in $PROGS; do
        if [ "$p" = wayd ]; then A+=("/bin/wayd=$wayd"); else A+=("/bin/$p=$TMPD/bin/$p.elf"); fi
    done
    bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/$tag.mkfs" 2>&1 || return 1
    local acc=(); [ -w /dev/kvm ] && acc=(-accel kvm -cpu host)
    timeout 600 qemu-system-x86_64 "${acc[@]}" -kernel "$TMPD/k0.img" -m "$GUEST_MB" \
        -append "$KERNEL_WORDS $words script=sh /t/g.sh;exit" \
        -serial "file:$TMPD/$tag.ser" -display none -no-reboot "${VIDEO[@]}" \
        -drive "file=$TMPD/$tag.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$TMPD/$tag.qemu" 2>&1 &
    local qpid=$! i=0
    while [ $i -lt 1500 ]; do
        grep -qaF "wlzc: done=1" "$TMPD/$tag.ser" 2>/dev/null && break
        kill -0 "$qpid" 2>/dev/null || break
        sleep 0.4; i=$((i + 1))
    done
    kill "$qpid" 2>/dev/null; wait "$qpid" 2>/dev/null
    rm -f "$TMPD/$tag.img"
    grep -qaF "wlzc: done=1" "$TMPD/$tag.ser"
}

echo "== 2. current tree =="
if run_guest main "$TMPD/bin/wayd.elf"; then ok "wlzc finished all phases"; else bad "wlzc did not finish"; tail -c 1500 "$TMPD/main.ser" | tr -cd '\11\12\40-\176' | sed 's/^/        /'; finish; fi
python3 -I tools/wayland/zcstat.py "$TMPD/main.ser" | sed 's/^/        /'
if [ -n "${ZC_MEASURE:-}" ]; then finish; fi
while IFS= read -r line; do
    case "$line" in OK*) ok "${line#OK   }" ;; FAIL*) bad "${line#FAIL }" ;; esac
done < <(python3 -I tools/wayland/zcstat.py "$TMPD/main.ser" check)

# counter_proof <tag> <mutant kind> <extra kernel words> <min red checks>
counter_proof() {
    local tag=$1 kind=$2 words=$3 need=$4 dir="$TMPD/usrc-$1"
    mkdir -p "$dir" "$TMPD/bin-$tag" && cp -r kernel/user/. "$dir/"
    bash tools/wayland/zcmutant.sh "$dir" "$kind" > "$TMPD/mut-$tag.txt" 2>&1 && ok "mutant $kind applied: $(tr '\n' ' ' < "$TMPD/mut-$tag.txt")" || { bad "mutant $kind does not apply"; sed 's/^/        /' "$TMPD/mut-$tag.txt"; return; }
    USRC="$dir" bash tools/sync/build.sh "$TMPD/bin-$tag" 0 wayd > "$TMPD/b-$tag.txt" 2>&1 && ok "mutant $kind wayd builds" || { bad "mutant $kind wayd does not build"; tail -5 "$TMPD/b-$tag.txt" | sed 's/^/        /'; return; }
    if ! run_guest "$tag" "$TMPD/bin-$tag/wayd.elf" "$words"; then bad "counter-proof $kind did not finish"; return; fi
    python3 -I tools/wayland/zcstat.py "$TMPD/$tag.ser" check > "$TMPD/$tag.txt"
    local red; red=$(grep -c '^FAIL' "$TMPD/$tag.txt")
    summary_quote "$TMPD/$tag.txt"
    [ "$red" -ge "$need" ] && ok "counter-proof $kind: $red checks go red" || bad "counter-proof $kind: only $red checks red (need $need)"
}

echo "== 3. counter-proof A: one bounding box, 1 ms frame pace, hidden windows drawn =="
counter_proof ctla A "" 3
echo "== 4. counter-proof B: a compose per band, no occlusion culling (word nocull) =="
counter_proof ctlb B nocull 2
echo "== 5. counter-proof C: a blended layer shaded pixel by pixel =="
counter_proof ctlc C "" 1
finish
