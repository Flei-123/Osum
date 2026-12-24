#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate usbonce: every xHCI controller is initialised exactly once per boot. Counter-proof: a kernel that brings
# the primary up a second time (the old election pass) must be caught. OLD_KERNEL=<mb> prints its timing too.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/qemu.sh >/dev/null 2>&1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
K=${HW_KERNEL:-$T/k.mb}
if [ -z "${HW_KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$K" >"$T/build.log" 2>&1 || { echo "build failed"; tail -20 "$T/build.log"; exit 1; }
fi
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 32768 --v3 /lib/ >/dev/null 2>&1
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

TWO=(-device qemu-xhci,id=c1 -device qemu-xhci,id=c2 -device usb-kbd,bus=c1.0 -device usb-mouse,bus=c2.0)
THREE=("${TWO[@]}" -device qemu-xhci,id=c3)

# boot <tag> <kernel> <qemu devices...>: serial log with a host time stamp per line, ends 8 s after the choice.
boot() {
    local tag=$1 kernel=$2; shift 2
    cp -f "$T/d.img" "$T/$tag.img"
    timeout 120 $QEMU_X86 -kernel "$kernel" -m 512 -append "usb hidgen ehcitest" -serial stdio -display none \
        -no-reboot -vga std -pidfile "$T/$tag.pid" -drive "file=$T/$tag.img,format=raw,if=ide,index=0" "$@" 2>/dev/null \
        | python3 -I -u -c 'import sys, time
for line in sys.stdin.buffer:
    sys.stdout.buffer.write(b"%.3f " % time.monotonic() + line)
    sys.stdout.flush()' > "$T/$tag.txt" &
    local pipe=$! w=0
    while [ $w -lt 90 ] && ! grep -qa 'usb: choice' "$T/$tag.txt" 2>/dev/null; do sleep 1; w=$((w+1)); done
    sleep 8
    [ -s "$T/$tag.pid" ] && kill "$(cat "$T/$tag.pid")" 2>/dev/null
    wait "$pipe" 2>/dev/null
}
# inits <tag> <unit>: how often that controller was brought up.
inits() { grep -ac "usb: xhci slots=.* hc=$2" "$T/$1.txt"; }
# once <tag> <controllers>: true when each of them was brought up exactly once.
once() {
    local u
    for u in $(seq 0 $(($2 - 1))); do
        [ "$(inits "$1" "$u")" = 1 ] || return 1
    done
}
counts() { local u; for u in $(seq 0 $(($2 - 1))); do printf 'hc%s=%s ' "$u" "$(inits "$1" "$u")"; done; }
# Milliseconds from the first controller line to the primary choice (host clock).
usb_ms() {
    awk '/usb: xhci slots=|controller found/ && !a { a = $1 } /usb: choice/ { b = $1 } END { if (a && b) printf "%d", (b - a) * 1000 }' "$T/$1.txt"
}
check() {
    local tag=$1 n=$2
    if once "$tag" "$n"; then ok "$tag: every controller initialised once ($(counts "$tag" "$n"))"
    else bad "$tag: controller initialised more or less than once ($(counts "$tag" "$n"))"; fi
    grep -qa 'driver=kbd' "$T/$tag.txt" && grep -qa 'driver=mouse' "$T/$tag.txt" \
        && ok "$tag: keyboard and mouse bound" || bad "$tag: keyboard or mouse missing"
    echo "  INFO  $tag: usb bring-up $(usb_ms "$tag") ms"
}

boot two "$K" "${TWO[@]}"
check two 2
boot three "$K" "${THREE[@]}"
check three 3

echo "== counter-proof: a second bring-up of the primary must go red"
SRC="$T/src"; mkdir -p "$SRC"
git ls-files -z -- . ':!docs' ':!pruef' ':!belege' | tar --null -cf - -T - | tar -xf - -C "$SRC"
sed -i 's/^    make_primary(state, best, k)$/&\n    let _again: u64 = bring_up(state, best, armed)/' "$SRC/kernel/usb/usb/usbstart.fi"
if cmp -s kernel/usb/usb/usbstart.fi "$SRC/kernel/usb/usb/usbstart.fi"; then
    bad "mutant: sed changed nothing"
elif (cd "$SRC" && bash tools/build-kernel.sh "$T/mutant.mb") >"$T/mutant.log" 2>&1; then
    boot mutant "$T/mutant.mb" "${TWO[@]}"
    if once mutant 2; then bad "mutant: double bring-up not noticed ($(counts mutant 2))"
    else ok "mutant: double bring-up goes red ($(counts mutant 2))"; fi
else
    bad "mutant: build failed"; tail -20 "$T/mutant.log"
fi

if [ -n "${OLD_KERNEL:-}" ]; then
    boot old "$OLD_KERNEL" "${TWO[@]}"
    echo "  INFO  old: $(counts old 2) usb bring-up $(usb_ms old) ms"
fi

echo "USBONCE: $pass passed, $fail failed"
[ $fail -eq 0 ]
