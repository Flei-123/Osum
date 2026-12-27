#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   [STICK_IMG=<stick of this tree, built when missing>] [OLD_STICK_IMG=<stick without the hardening>] bash tools/mscstall/run.sh
# Stick-read hardening: a stick that answers big reads too slowly steps the run length down, a stick that
# stops answering is declared stalled and the boot falls back to the RAM copy instead of spinning,
# and the boot word nomscrun restores one BOT command per sector. Run through heavy; MSCSTALL_KEEP=<dir> keeps the serial logs.
set -uo pipefail
cd "$(dirname "$0")/../.."
OLD_STICK_IMG=${OLD_STICK_IMG:-}
FAST_BPS=${FAST_BPS:-35000000}
FAST_IOPS=${FAST_IOPS:-2000}
SLOW_BIG_BPS=${SLOW_BIG_BPS:-60000}
DEAD_BPS=${DEAD_BPS:-100}
FAULT_TRIGGER=${FAULT_TRIGGER:-usb: msc blocks=}
BOOT_WAIT=${BOOT_WAIT:-240}
FAULT_WAIT=${FAULT_WAIT:-150}
LATE_TRIGGER=${LATE_TRIGGER:-init: dienste=}
SILENT_IO_S=${SILENT_IO_S:-7}
SLOW_FLUSH_S=${SLOW_FLUSH_S:-3}
FLUSH_SEEN_WAIT=${FLUSH_SEEN_WAIT:-60}
MAX_NOMSCRUN_MIN_OPS=${MAX_NOMSCRUN_MIN_OPS:-20000}
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
OUT=$(mktemp -d); QP=
trap '[ -n "$QP" ] && kill "$QP" 2>/dev/null; [ -n "${MSCSTALL_KEEP:-}" ] && cp "$OUT"/*.ser "$MSCSTALL_KEEP"/ 2>/dev/null; rm -rf "$OUT"' EXIT

. tools/lib/stick-img.sh
need_stick_img "$OUT" || exit 1

# slow <io|flush> on|off: see slowdisk.c
mkdir -p "$OUT/slow"
gcc -shared -fPIC -o "$OUT/slowdisk.so" tools/mscstall/slowdisk.c -ldl || { bad "slowdisk.c does not build"; exit 1; }
slow() { if [ "$2" = on ]; then touch "$OUT/slow/$1"; else rm -f "$OUT/slow/$1"; fi; }

# boot_stick <name> <img> [extra cmdline word]: starts QEMU with a throttled xHCI stick, serial in $OUT/<name>.ser.
boot_stick() {
    local name=$1 img=$2 word=${3:-}
    cp --reflink=auto "$img" "$OUT/$name.img"; cp /usr/share/OVMF/OVMF_VARS_4M.fd "$OUT/$name.vars"
    if [ -n "$word" ]; then
        mcopy -i "$OUT/$name.img@@1048576" ::/osboot.cfg "$OUT/$name.cfg"
        python3 -I - "$OUT/$name.cfg" "$word" <<'PY'
import re, sys
path, word = sys.argv[1], sys.argv[2]
text = open(path).read()
text = re.sub(r"^(cmdline .*)$", lambda m: m.group(1) + " " + word, text, count=1, flags=re.M)
open(path, "w").write(text)
PY
        mcopy -o -i "$OUT/$name.img@@1048576" "$OUT/$name.cfg" ::/osboot.cfg
    fi
    env LD_PRELOAD="$OUT/slowdisk.so" SLOWDISK_DIR="$OUT/slow" SLOWDISK_IO_S="$SILENT_IO_S" SLOWDISK_FLUSH_S="$SLOW_FLUSH_S" qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 4 -m 2048 \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file="$OUT/$name.vars" \
        -drive "if=none,id=stick,format=raw,file=$OUT/$name.img,throttling.bps-total=$FAST_BPS,throttling.iops-total=$FAST_IOPS" \
        -device qemu-xhci,id=xh1 -device usb-storage,bus=xh1.0,drive=stick,bootindex=0 -device usb-kbd,bus=xh1.0 \
        -device virtio-vga -serial "file:$OUT/$name.ser" -monitor "unix:$OUT/$name.mon,server,nowait" -display none -no-reboot \
        > "$OUT/$name.q" 2>&1 &
    QP=$!
}

stop_stick() { kill "$QP" 2>/dev/null; wait "$QP" 2>/dev/null; QP=; }
mon() { printf '%s\n' "$2" | timeout 10 socat -t10 - "UNIX-CONNECT:$OUT/$1.mon" 2>/dev/null | tr -d '\r'; }
ser_has() { grep -aq -- "$2" "$OUT/$1.ser" 2>/dev/null; }

wait_ser() { # name text seconds
    local t=0
    while [ "$t" -lt $(( $3 * 5 )) ]; do
        ser_has "$1" "$2" && return 0
        kill -0 "$QP" 2>/dev/null || return 1
        sleep 0.2; t=$((t+1))
    done
    return 1
}

fault_after_trigger() { # name bps [trigger]
    wait_ser "$1" "${3:-$FAULT_TRIGGER}" "$BOOT_WAIT" || return 1
    mon "$1" "block_set_io_throttle stick $2 0 0 $FAST_IOPS 0 0" > /dev/null
}

want() { [ -z "${CASES:-}" ] || [[ " $CASES " == *" $1 "* ]]; }

read_ops() { mon "$1" "info blockstats" | tr ' ' '\n' | awk -F= '/^rd_operations=/{if($2>o)o=$2} END{print o+0}'; }

want 1 && {
echo "== 1. healthy stick: login screen, no step-down and no stall =="
boot_stick good "$STICK_IMG"
if wait_ser good "glogin: ready" "$BOOT_WAIT"; then ok "login screen reached"; else bad "login screen not reached"; fi
ser_has good "mscrun: run limit" && bad "run limit dropped on a healthy stick" || ok "run limit stays at the top step"
ser_has good "mscrun: stick stalled" && bad "healthy stick declared stalled" || ok "healthy stick not declared stalled"
default_ops=$(read_ops good)
stop_stick

}
want 2 && {
echo "== 2. big reads too slow ($SLOW_BIG_BPS B/s after the stick came up): run length steps down =="
boot_stick slowbig "$STICK_IMG"
fault_after_trigger slowbig "$SLOW_BIG_BPS" || bad "stick never came up"
if wait_ser slowbig "mscrun: run limit sectors=" "$FAULT_WAIT"; then ok "run length stepped down"; else bad "no step-down within ${FAULT_WAIT}s"; fi
stop_stick

}
want 3 && {
echo "== 3. stick stops answering during the mount ($DEAD_BPS B/s): RAM copy instead of the spinner =="
boot_stick dead "$STICK_IMG"
fault_after_trigger dead "$DEAD_BPS" || bad "stick never came up"
if wait_ser dead "using the RAM copy" "$FAULT_WAIT"; then ok "boot fell back to the RAM copy"; else bad "no RAM copy fallback"; fi
stop_stick

}
# QEMU freezes the guest CPU while it cancels a request, so the hang detector may fire for the emulator: it only
# reports here (nminoreset), and the proof is that the system goes on afterwards.
want 3b && {
echo "== 3b. stick stops answering after the root is mounted: stall declared, the boot goes on once it answers =="
boot_stick late "$STICK_IMG" nminoreset
wait_ser late "$LATE_TRIGGER" "$BOOT_WAIT" || bad "root never mounted"
slow io on
if wait_ser late "mscrun: stick stalled" "$FAULT_WAIT"; then ok "stall declared after the mount"; else bad "no stall declared within ${FAULT_WAIT}s"; fi
slow io off
if wait_ser late "glogin: ready" "$BOOT_WAIT"; then ok "login screen reached after the stick came back"; else bad "no login screen after the stick came back"; fi
stop_stick

}
want 3c && {
echo "== 3c. every cache flush of the stick takes ${SLOW_FLUSH_S}s: waited for, no command lost =="
slow flush on
boot_stick slowflush "$STICK_IMG"
if wait_ser slowflush "glogin: ready" "$BOOT_WAIT"; then ok "login screen reached"; else bad "login screen not reached"; fi
flushes=0
for _ in $(seq "$FLUSH_SEEN_WAIT"); do
    flushes=$(mon slowflush "info blockstats" | grep -o 'flush_operations=[0-9]*' | cut -d= -f2 | sort -n | tail -1)
    [ "${flushes:-0}" -ge 1 ] && break
    sleep 1
done
[ "${flushes:-0}" -ge 1 ] && ok "the stick was flushed $flushes times" || bad "no flush seen, the case proves nothing"
ser_has slowflush "mscrun: stick stalled" && bad "slow stick declared stalled" || ok "slow stick not declared stalled"
ser_has slowflush "hang: detected" && bad "the hang detector fired during a flush" || ok "no hang reported during the flushes"
stop_stick
slow flush off

}
want 4 && {
echo "== 4. boot word nomscrun: one command per sector =="
mcopy -i "$STICK_IMG@@1048576" ::/osboot.cfg "$OUT/menu.cfg" 2>/dev/null
entry_cmdline=$(awk '/^entry /{on=($0 ~ /\(slow stick reads\)/)} on && /^cmdline /{print; exit}' "$OUT/menu.cfg")
case " $entry_cmdline " in *" nomscrun "*) ok "menu entry (slow stick reads) carries nomscrun";; *) bad "menu entry (slow stick reads) missing or without nomscrun";; esac
case " $entry_cmdline " in *" modfs "*) bad "menu entry (slow stick reads) runs from the RAM copy";; *) ok "menu entry (slow stick reads) reads the stick";; esac
boot_stick nomscrun "$STICK_IMG" nomscrun
wait_ser nomscrun "glogin: ready" "$BOOT_WAIT" && nomscrun_ops=$(read_ops nomscrun) || nomscrun_ops=0
stop_stick
if [ "$nomscrun_ops" -ge "$MAX_NOMSCRUN_MIN_OPS" ] && [ "${default_ops:-0}" -lt "$nomscrun_ops" ]; then
    ok "read commands to the login screen: $nomscrun_ops with nomscrun, ${default_ops:-0} default"
else
    bad "read commands to the login screen: $nomscrun_ops with nomscrun, ${default_ops:-0} default"
fi

}
want 5 && {
echo "== 5. counter-proof: the stick without the hardening =="
if [ -z "$OLD_STICK_IMG" ]; then echo "  (OLD_STICK_IMG not set)"; else
    boot_stick old "$OLD_STICK_IMG"
    fault_after_trigger old "$DEAD_BPS" "$LATE_TRIGGER" || bad "old stick: root never mounted"
    if wait_ser old "hang: resetting the box" "$FAULT_WAIT"; then ok "old stick: the hang detector resets the box"; else bad "old stick: no hang reset (no counter-proof)"; fi
    ser_has old "mscrun: stick stalled" && bad "old stick has the stall line" || ok "old stick has no stall line"
    stop_stick
fi
}
echo "MSCSTALL: $pass ok, $fail fail"
[ "$fail" = 0 ]
