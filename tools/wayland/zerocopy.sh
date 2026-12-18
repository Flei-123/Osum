#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/zerocopy.sh -- what one wl_surface.commit costs between wayd and the scan-out, and the savings on it.
#
#   /root/jarvis/bin/heavy bash tools/wayland/zerocopy.sh [<work dir>]
#   ZC_MEASURE=1  only print the numbers (baseline of a tree without the savings), no verdicts
#
# wlzc (libwayland client) commits 100 full, 100 small and 100 scattered-damage frames and prints /proc/frames before and
# after each phase (frames.blit.* = WM_BLIT copies and composes, frames.comp.* = the compositor). zcstat.py turns the
# differences into per-commit figures and checks them:
#   - copied pixels per commit follow the damage rectangles (full / 32x32 / three 16x16)
#   - one compose per commit, however many rectangles the commit copied
#   - frame callbacks arrive at the 60 Hz vblank pace, none while the window is minimized
# Counter-proofs: the same client against a wayd whose copy path is patched back (USRC copy), every check must go red.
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

echo "== 1. build =="
. tools/lib/firnenv.sh
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 && ok "firnc0 builds $(echo $PROGS | wc -w) programs" || { bad "the programs do not build"; tail -10 "$TMPD/b.txt" | sed 's/^/        /'; finish; }
./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1 && ok "the kernel builds" || { bad "the kernel does not build"; tail -5 "$TMPD/k.txt" | sed 's/^/        /'; finish; }
if musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
        -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -o "$TMPD/wlzc" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wlzc.c \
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
    local A=(build "$TMPD/$tag.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf"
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
    timeout 600 qemu-system-x86_64 "${acc[@]}" -kernel "$TMPD/k0.img" -m 768 \
        -append "$KERNEL_WORDS $words script=sh /t/g.sh;exit" \
        -serial "file:$TMPD/$tag.ser" -display none -no-reboot -vga std \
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

echo "== 3. counter-proof: wayd with the savings patched back =="
CTL="$TMPD/usrc"
mkdir -p "$CTL" && cp -r kernel/user/. "$CTL/"
bash tools/wayland/zcmutant.sh "$CTL" > "$TMPD/mut.txt" 2>&1 && ok "mutant applied: $(tr '\n' ' ' < "$TMPD/mut.txt")" || { bad "mutant does not apply"; cat "$TMPD/mut.txt" | sed 's/^/        /'; finish; }
mkdir -p "$TMPD/binctl"
USRC="$CTL" bash tools/sync/build.sh "$TMPD/binctl" 0 wayd > "$TMPD/bctl.txt" 2>&1 && ok "mutant wayd builds" || { bad "mutant wayd does not build"; tail -5 "$TMPD/bctl.txt" | sed 's/^/        /'; finish; }
if run_guest ctl "$TMPD/binctl/wayd.elf" "${ZC_CONTROL_WORDS:-}"; then
    python3 -I tools/wayland/zcstat.py "$TMPD/ctl.ser" check > "$TMPD/ctl.txt"
    nfail=$(grep -c '^FAIL' "$TMPD/ctl.txt")
    sed 's/^/        /' "$TMPD/ctl.txt"
    [ "$nfail" -ge 4 ] && ok "counter-proof: $nfail checks go red without the savings" || bad "counter-proof: only $nfail checks red"
else
    bad "counter-proof run did not finish"
fi
finish
