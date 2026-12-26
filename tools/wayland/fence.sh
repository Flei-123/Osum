#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate wayfence (QEMU): wayd shows a GPU frame when its rendering is done (kernel/user/wayd/wd_fence.fi). The client
# (wlfence.c) commits dma-bufs of the fake render driver lkpi-fakeuapi that carry a late fence. The frame may only be answered
# after the fence, a second client goes on meanwhile, and a fence that never comes holds a window for a tenth of a second.
# Counter-proofs: a wayd that never waits, and one that waits inside the request.
# Env: KERNEL=<prebuilt .mb>, WLF_KEEP=<dir> (keep the serial logs).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin WAYFENCE-GATE
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
D=$(mktemp -d)
trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
fin() {
    [ -z "${WLF_KEEP:-}" ] || { mkdir -p "$WLF_KEEP" && cp "$D"/*.klar "$WLF_KEEP"/ 2>/dev/null; }
    summary_emit "$pass" "$fail"; exit $?
}
CPU=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU=(-cpu host)
WLB=${WLBUILD:-/root/wl-build}
PROTO=assets/wayland/linux-dmabuf-unstable-v1.xml
PROGS="sh sleep echo cat wayd"

export LKPI_TREE; LKPI_TREE=$(lkpi_drm_tree "$D" 2> "$D/fetch.txt") || { bad "fetch drmtree"; tail -3 "$D/fetch.txt"; fin; }
bash compat/linuxkpi/gembridge/qemu/build.sh "$D/pkg" fakeuapi > "$D/build.txt" 2>&1 && ok "driver package builds" || { bad "driver package"; tail -5 "$D/build.txt"; fin; }
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -5 "$D/p.txt"; fin; }
if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.mb"; ok "kernel supplied"; else
    bash tools/build-kernel.sh "$D/k.mb" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
wayland-scanner client-header $PROTO "$D/linux-dmabuf-unstable-v1-client-protocol.h" && wayland-scanner private-code $PROTO "$D/dmabuf.c" \
    && musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -I"$D" \
        -o "$D/wlfence" tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/wlfence.c "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" "$D/dmabuf.c" \
        -L"$WLB/musl-root/lib" -lwayland-client -lffi 2> "$D/wl.txt" && ok "client builds" || { bad "client"; grep error "$D/wl.txt" | head -5; fin; }

printf 'sleep 10\nwayd /tmp/wayland-0 2000000000 20000 t d &\nsleep 3\nwlfence /tmp/wayland-0\necho ==END==\nsleep 60\n' > "$D/s.sh"
printf 'tiers=native+compat\n' > "$D/drvstore.conf"

runvm() { # <name> <wayd program>
    local name=$1 pid i=0 f p files="/lib/drivers/ /lib/drivers/lkpi-fakeuapi/"
    for f in "$D"/pkg/pkg/lkpi-fakeuapi/*; do files="$files /lib/drivers/lkpi-fakeuapi/${f##*/}=$f"; done
    for p in sh sleep echo cat; do files="$files /bin/$p=$D/bin/$p.elf"; done
    bash tools/mkfsfi/mkfs.sh build "$D/disk.img" 40000 /lib/ /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ /var/log/ /usr/ /usr/share/ /usr/share/wayd/ \
        /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf "/bin/wayd=$2" "/bin/wlfence=$D/wlfence" "/t/s.sh=$D/s.sh" \
        "/etc/drvstore.conf=$D/drvstore.conf" $files > "$D/mkfs.txt" 2>&1 || { bad "disk"; tail -3 "$D/mkfs.txt"; fin; }
    timeout 200 $QEMU_X86 "${CPU[@]}" -smp 2 -kernel "$D/k.mb" -m 768 -vga std -display none -device pci-testdev \
        -append "gfx disp wm wmdauer wmshell osum vfs script=sh /t/s.sh;exit" -serial "file:$D/$name.ser" -no-reboot \
        -drive "file=$D/disk.img,format=raw,if=ide,index=0" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/$name.qemu" 2>&1 &
    pid=$!
    while [ $i -lt 760 ] && ! grep -qa "==END==" "$D/$name.ser" 2>/dev/null && kill -0 $pid 2>/dev/null; do sleep 0.25; i=$((i+1)); done
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$D/$name.ser" > "$D/$name.klar"
}
# value <run> <frame> <field>; -1 when the line is missing.
value() { local v; v=$(grep -a "^wlfence: $2 done=1 " "$D/$1.klar" | tail -1 | grep -o "$3=[0-9]*" | cut -d= -f2); echo "${v:--1}"; }
# A wait inside a request costs the other client the whole 60 ms fence; without one it is about 5 ms, up to 31 on a loaded host.
STALL_MS=45
between() { # <text> <value> <low> <high>
    [ "$2" -ge "$3" ] && [ "$2" -le "$4" ] && ok "$1 ($2 ms)" || bad "$1: $2 ms, want $3..$4"
}
# mutant <name> <file below kernel/user> <sed expression>: builds a changed wayd, prints its path.
mutant() {
    local m="$D/$1"
    mkdir -p "$m/bin"; cp -r kernel/user "$m/user"
    sed -i "$3" "$m/user/$2"; cmp -s "$m/user/$2" "kernel/user/$2" && return 1
    USRC="$m/user" bash tools/sync/build.sh "$m/bin" 0 wayd > "$m/build.txt" 2>&1
}

runvm new "$D/bin/wayd.elf"
grep -a '^wlfence:' "$D/new.klar" | sed 's/^/        | /'
grep -qa "lkpi: /dev/dri served by fakegc" "$D/new.klar" && ok "driver serves /dev/dri" || bad "driver did not take /dev/dri"
grep -qa "EXCEPTION" "$D/new.klar" && bad "kernel exception" || ok "no kernel exception"
between "a finished frame is shown at once" "$(value new ready frame_ms)" 0 50
[ "$(value new late rendered)" = 1 ] && ok "an unfinished frame is not shown before its fence" || bad "an unfinished frame was shown: $(grep -a '^wlfence: late' "$D/new.klar")"
between "and right after it" "$(value new late frame_ms)" 50 98
between "another client goes on meanwhile" "$(value new late other_ms)" 0 $STALL_MS
between "the next finished frame is shown at once" "$(value new again frame_ms)" 0 50
between "a fence that never comes holds the window for a tenth of a second" "$(value new hung frame_ms)" 90 250
between "another client goes on next to a hung frame" "$(value new hung other_ms)" 0 $STALL_MS

if mutant nowait wayd/wd_fence.fi 's/^    if unfinished == NONE {/    if true {/'; then
    runvm nowait "$D/nowait/bin/wayd.elf"
    [ "$(value nowait late rendered)" = 0 ] && ok "counter-proof: without the check the unfinished frame is shown" || bad "mutant 'never waits': $(grep -a '^wlfence: late' "$D/nowait.klar")"
else bad "mutant 'never waits' does not build"; fi
if mutant blocking wayd/wd_gem.fi 's/(&poll_entry\[0 as usize\]) as u64, 1, 0)/(\&poll_entry[0 as usize]) as u64, 1, 100)/'; then
    runvm blocking "$D/blocking/bin/wayd.elf"
    slow=$(value blocking late other_ms)
    [ "$slow" -gt $STALL_MS ] && ok "counter-proof: a wait inside the request stops the other client ($slow ms)" || bad "mutant 'blocking wait': the other client waited $slow ms"
else bad "mutant 'blocking wait' does not build"; fi
fin
