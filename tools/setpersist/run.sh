#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/setpersist/run.sh -- EVERY system setting survives a reboot.
#
#   bash tools/setpersist/run.sh
#
# Boot 1 of a QEMU guest sets each key of /etc/settings.schema to a value
# other than its default over the action bus; boot 2 of the SAME disk reads
# them all back. Section 2 is the counter-probe: a settingsd that does not
# write its database must turn the gate red. The desktop half (display.scale
# beats the EDID size at boot) lives in tools/setpersist/desktop.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
. tools/lib/summary.sh
summary_begin SETPERSIST
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT
BLOCKS=20000
PROGS="sh cat echo sleep orientbus act settingsd"
ACCEL=tcg; [ -w /dev/kvm ] && ACCEL=kvm

build_progs() { # <bindir> <treeroot>
    mkdir -p "$1"
    ( cd "$2" && bash tools/sync/build.sh "$1" 0 $PROGS ) > "$TMPD/build.txt" 2>&1
}

boot() { # <image> <script-in-image> <serial-out>
    timeout 170 qemu-system-x86_64 -accel "$ACCEL" -smp 1 -kernel "$TMPD/k0.img" -m 512 \
        -append "osum vfs nokbd bus script=sh $2;exit" -serial "file:$3" -display none -no-reboot \
        -drive "file=$1,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$3" > "$3.clean" 2>/dev/null || true
}

make_image() { # <image> <bindir> <script1> <script2>
    local -a A=(build "$1" $BLOCKS /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /etc/actions.d/ /etc/orientbus/ /var/ /var/log/)
    local p
    for p in $PROGS; do A+=("/bin/$p=$2/$p.elf"); done
    A+=("/etc/settings.schema=etc/settings.schema" "/etc/actions.d/settings.actions=etc/actions.d/settings.actions"
        "/t/s1.sh=$3" "/t/s2.sh=$4")
    bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 || { bad "mkfs failed"; tail -3 "$TMPD/mkfs.txt"; }
}

# one full cycle on a tree: boot 1 sets, boot 2 (same disk) reads; prints the verdict
cycle() { # <label> <bindir>
    local head='orientbus serve 60000 &
sleep -m 300
settingsd serve 60000 &
sleep 1'
    { echo "$head"; python3 -I tools/setpersist/plan.py set etc/settings.schema; echo "echo ==END=="; } > "$TMPD/$1-s1.sh"
    { echo "$head"; python3 -I tools/setpersist/plan.py get etc/settings.schema; echo "echo ==END=="; } > "$TMPD/$1-s2.sh"
    make_image "$TMPD/$1.img" "$2" "$TMPD/$1-s1.sh" "$TMPD/$1-s2.sh"
    boot "$TMPD/$1.img" /t/s1.sh "$TMPD/$1-1.ser"
    boot "$TMPD/$1.img" /t/s2.sh "$TMPD/$1-2.ser"
    grep -qa '==END==' "$TMPD/$1-1.ser.clean" || bad "$1: boot 1 did not finish"
    grep -qa '==END==' "$TMPD/$1-2.ser.clean" || bad "$1: boot 2 did not finish"
    python3 -I tools/setpersist/plan.py check etc/settings.schema "$TMPD/$1-1.ser.clean" "$TMPD/$1-2.ser.clean" > "$TMPD/$1.verdict"
}

echo "== 1. build =="
. tools/lib/firnenv.sh
if build_progs "$TMPD/bin" "$(pwd)"; then ok "programs build ($PROGS)"; else bad "programs do not build"; tail -5 "$TMPD/build.txt"; fi
if bash tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1; then ok "kernel builds"; else bad "kernel does not build"; tail -5 "$TMPD/k.txt"; fi

echo "== 2. every key survives a reboot =="
cycle main "$TMPD/bin"
grep -a -E '^  (FAIL|SKIP) ' "$TMPD/main.verdict" | sed 's/^/        /'
good=$(grep -c '^  OK ' "$TMPD/main.verdict"); badn=$(grep -c '^  FAIL ' "$TMPD/main.verdict")
total=$(sed -n 's/^PERSIST-COUNT \([0-9]*\) .*/\1/p' "$TMPD/main.verdict")
[ "${total:-0}" -ge 50 ] && ok "the schema yields $total checked keys" || bad "too few keys checked: ${total:-0}"
[ "$badn" = 0 ] && [ "$good" = "${total:-x}" ] && ok "all $good keys read back after the reboot" || bad "$badn keys lost their value ($good kept)"

echo "== 3. counter-probe: a settingsd that stores nothing =="
M="$TMPD/mut"; mkdir -p "$M"
tar -C "$(pwd)" --exclude=.git -cf - . | tar -C "$M" -xf -
sed -i 's/return actwire.kvfile_set((&P_DB\[0 as usize\]) as u64, setschema.key(i), v)/return true/' "$M/kernel/user/settingsd.fi"
if cmp -s "$M/kernel/user/settingsd.fi" kernel/user/settingsd.fi; then bad "mutant changed nothing"; else
    if build_progs "$TMPD/mbin" "$M"; then
        cycle mut "$TMPD/mbin"
        mbad=$(grep -c '^  FAIL ' "$TMPD/mut.verdict")
        [ "$mbad" -ge 5 ] && ok "mutant loses $mbad keys: the gate goes red" || bad "mutant lost only $mbad keys"
    else bad "mutant does not build"; fi
fi
rm -rf "$M"
summary_emit "$pass" "$fail" 5
