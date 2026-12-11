#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Unloading a Wi-Fi driver package while the stack has a link must not crash the kernel.
# Regression 11.12.2026: Lenovo panic in lkwifi.call1 right after `drvctl unload lkpi-rtw89`: iwlwifi and rtw89 never
# unregistered their lkwifi table, so the wlan task kept calling function pointers into the freed module.
# The package under test is the fake radio with its unregister call removed (like those two); only the kernel-side
# release in drvstore keeps the stack out of the freed code. Counter-proof: the same package on a kernel built
# without the fix (LKPI_UNLOAD_OLD_KERNEL, else built from the parent of the commit that added lkwifi.drop_table).
# Second scenario (regression 11.12.2026, lkwifi 32-slot limit): ten unload/load cycles of the good package. Every radio
# registration takes 11 cells of the kernel's C-entry-point table; before the owner-tagged table (lib/ccells.fi) they were
# never given back, so the third registration failed. Counter-proof: the kernel built from the parent of the commit that added
# lib/ccells.fi (it has the unload fix, so it does not crash, it just runs out of cells).
# Env: LKPI_UNLOAD_NEW_KERNEL (skip the kernel build), LKPI_UNLOAD_OLD_KERNEL (before the unload fix),
# LKPI_UNLOAD_CELLS_KERNEL (before the cell release),
# LKPI_UNLOAD_OUT (keep the serial logs and the kernel images k-*.img, which can be passed back in to skip the builds).
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
keep() { [ -n "${LKPI_UNLOAD_OUT:-}" ] && mkdir -p "$LKPI_UNLOAD_OUT" && cp "$D"/*.klar "$D"/k-*.img "$LKPI_UNLOAD_OUT"/ 2>/dev/null; return 0; }
fin() { keep; echo "LKPI-UNLOAD: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
command -v qemu-system-x86_64 >/dev/null || { echo "LKPI-UNLOAD: skipped, no qemu"; exit 0; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. tools/lib/firnenv.sh
. compat/linuxkpi/flags.sh
lkpi_fetch_headers wifi "$D/hdr" && export LKPI_INC || { echo "LKPI-UNLOAD: header fetch failed"; exit 1; }
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
SHIM=compat/linuxkpi/shim
PROGS="sh cat echo drvctl sleep"

# A kernel image of the tree $1 (a git worktree path or "." for this one).
build_kernel() {
    local tree=$1 img=$2
    (cd "$tree" && FIRNLIB="$(pwd)/lib" ./tools/build-kernel.sh "$img" --stufe 0 --testbed) > "$img.log" 2>&1
}

# The oldest commit in which $1 contains $2; with an empty $2 the commit that added the file.
first_commit_adding() {
    if [ -z "$2" ]; then git log --reverse --diff-filter=A --format=%H -- "$1" | head -n 1
    else git log --reverse --format=%H -S"$2" -- "$1" | head -n 1; fi
}

# A kernel image of the commit $1, built in a throw-away worktree $3.
build_kernel_of() {
    git worktree add --detach "$3" "$1" > "$3.wt.txt" 2>&1 && build_kernel "$3" "$2"
    git worktree remove --force "$3" > /dev/null 2>&1
}

bash compat/linuxkpi/wifimod.sh "$D/m" > "$D/mod.txt" 2>&1 && ok "wifi shim and fake radio build, closure ok" || { bad "module build"; tail -5 "$D/mod.txt"; fin; }
PK_GOOD=$(bash compat/linuxkpi/wifipack.sh "$D/m/linuxkpiwifi.omod" "$D/m/wififake_drv.omod" "$D/pk-good" 2> "$D/pack-good.txt")
# The fake radio's exit without the table unregistration: what iwlwifi and rtw89 did.
mu="$D/mu-nodetach"; cp -r "$SHIM" "$mu"; sed -i '/lkpi_wifi_glue_detach();/d' "$mu/driver/wifi_fake.c"
cmp -s "$mu/driver/wifi_fake.c" "$SHIM/driver/wifi_fake.c" && { bad "nodetach mutant did not apply"; fin; }
bash compat/linuxkpi/wifimod.sh "$D/mo-nodetach" "$mu" > "$D/mod-nodetach.txt" 2>&1 || { bad "nodetach mutant does not build"; tail -3 "$D/mod-nodetach.txt"; fin; }
PK_NODETACH=$(bash compat/linuxkpi/wifipack.sh "$D/mo-nodetach/linuxkpiwifi.omod" "$D/mo-nodetach/wififake_drv.omod" "$D/pk-nodetach" 2> "$D/pack-nodetach.txt")
[ -d "$PK_GOOD" ] && [ -d "$PK_NODETACH" ] && ok "store packages built (good, exit without unregistering)" || { bad "packages"; fin; }

mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/p.txt"; fin; }
NEW_K="${LKPI_UNLOAD_NEW_KERNEL:-$D/k-new.img}"
[ -n "${LKPI_UNLOAD_NEW_KERNEL:-}" ] || build_kernel . "$NEW_K"
[ -s "$NEW_K" ] && ok "kernel with the unload fix builds" || { bad "new kernel"; tail -5 "$NEW_K.log"; fin; }
OLD_K="${LKPI_UNLOAD_OLD_KERNEL:-$D/k-old.img}"
if [ -z "${LKPI_UNLOAD_OLD_KERNEL:-}" ]; then
    fix=$(first_commit_adding kernel/net/lkwifi.fi 'fn drop_table')
    build_kernel_of "$fix^" "$OLD_K" "$D/old"
fi
[ -s "$OLD_K" ] && ok "kernel without the fix is available for the counter-proof" || { bad "old kernel"; tail -5 "$OLD_K.log" 2>/dev/null; fin; }
CELLS_K="${LKPI_UNLOAD_CELLS_KERNEL:-$D/k-cells.img}"
[ -n "${LKPI_UNLOAD_CELLS_KERNEL:-}" ] || build_kernel_of "$(first_commit_adding kernel/lib/ccells.fi '')^" "$CELLS_K" "$D/cells"
[ -s "$CELLS_K" ] && ok "kernel without the cell release is available for the cycle counter-proof" || { bad "cells kernel"; tail -5 "$CELLS_K.log" 2>/dev/null; fin; }

{
    echo 'echo ==START=='
    for i in 1 2 3 4 5 6 7 8; do echo 'sleep 6'; done
    echo 'echo ==LINK=='
    echo 'cat /proc/wlan'
    echo 'drvctl unload lkpi-wififake'
    echo 'echo ==UNLOADED=='
    for i in 1 2 3; do echo 'sleep 6'; done
    echo 'echo ==AFTER=='
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$D/s.sh"
CYCLES=10
{
    echo 'echo ==START=='
    for i in 1 2 3 4 5 6 7 8; do echo 'sleep 6'; done
    for c in $(seq 1 $CYCLES); do
        echo "echo ==CYCLE $c=="
        echo 'drvctl unload lkpi-wififake'
        echo 'sleep 3'
        # A process that stays pins frames, so the module reloads at a new address; at the same address the cells
        # of the previous load would be found again and hide the leak.
        echo '/bin/sh -c "sleep 900 &"'
        echo 'drvctl load lkpi-wififake'
        echo 'sleep 12'
    done
    echo 'echo ==LINK=='
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$D/cycles.sh"
printf 'tiers=native+compat\n' > "$D/conf-both"
printf 'ssid OrientFake\npsk orient-fake-pw1\n' > "$D/good.conf"

mkimg() {
    local name=$1 pkg=$2 files="/lib/drivers/ /lib/drivers/$(basename "$2")/" f
    for f in $(ls "$pkg"); do files="$files /lib/drivers/$(basename "$pkg")/$f=$pkg/$f"; done
    bash tools/mkfsfi/mkfs.sh build "$D/d-$name.img" 20000 /lib/ \
        /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
        "/t/s.sh=$D/s.sh" "/t/cycles.sh=$D/cycles.sh" "/etc/drvstore.conf=$D/conf-both" "/etc/wlan.conf=$D/good.conf" $files > "$D/mkfs-$name.txt" 2>&1 || tail -3 "$D/mkfs-$name.txt"
}
runvm() {
    local name=$1 kernel=$2 script=${3:-s.sh}
    timeout 300 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$kernel" -m 512 \
        -append "osum vfs nic script=sh /t/$script;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot -nic none -device edu \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}
mkimg fix "$PK_NODETACH"; mkimg fixgood "$PK_GOOD"; mkimg old "$PK_NODETACH"; mkimg cyc "$PK_GOOD"; mkimg cycold "$PK_GOOD"
runvm fix "$NEW_K" & runvm fixgood "$NEW_K" & runvm old "$OLD_K" &
runvm cyc "$NEW_K" cycles.sh & runvm cycold "$CELLS_K" cycles.sh &
wait

for v in fix fixgood; do
    has "$D/$v.klar" "lkpi: wifi fake radio registered" "$v: fake radio registered"
    awk '/==LINK==/{f=1} /==UNLOADED==/{f=0} f' "$D/$v.klar" > "$D/$v.link"
    has "$D/$v.link" "auto=up rc=0" "$v: the link was up when the package was unloaded"
    has "$D/$v.klar" "unload lkpi-wififake ok" "$v: drvctl unload answered ok"
    has "$D/$v.klar" "==END==" "$v: script ran to the end after the unload"
    hasnot "$D/$v.klar" "EXCEPTION" "$v: no kernel exception"
    awk '/==AFTER==/{f=1} /==END==/{f=0} f' "$D/$v.klar" > "$D/$v.after"
    has "$D/$v.after" "driver=waiting" "$v: the stack let go of the unloaded driver"
done
# Counter-proof: without the fix the stack runs into the freed module (the trace names the lkwifi call wrapper).
has "$D/old.klar" "lkpi: wifi fake radio registered" "counter-proof: the old kernel bound the same package before the unload"
has "$D/old.klar" "EXCEPTION" "counter-proof: the kernel without the fix takes an exception after the unload"
# The kernel without the fix names the call `lkwifi.call<n>` (the wrapper before `invoke` existed).
grep -qaE 'lkwifi\.(invoke|call[0-9])' "$D/old.klar" && ok "counter-proof: the fault is the call through the table of the unloaded driver" \
    || bad "counter-proof: the trace does not name a call through the lkwifi table"

# Ten unload/load cycles: the radio registers once at boot and once per cycle; each registration needs 11 table cells.
registered() { grep -acF "lkpi: wifi fake radio registered" "$1"; }
[ "$(registered "$D/cyc.klar")" -eq $((CYCLES + 1)) ] && ok "cycles: the radio registered at boot and after every one of $CYCLES reloads" \
    || bad "cycles: $(registered "$D/cyc.klar") registrations, wanted $((CYCLES + 1))"
hasnot "$D/cyc.klar" "EXCEPTION" "cycles: no kernel exception"
hasnot "$D/cyc.klar" "not registered" "cycles: no registration was refused"
awk '/==LINK==/{f=1} /==END==/{f=0} f' "$D/cyc.klar" > "$D/cyc.link"
has "$D/cyc.link" "auto=up rc=0" "cycles: the link is up after the last reload"
# Counter-proof: the kernel that never gives cells back registers the radio twice, then the third call is refused.
[ "$(registered "$D/cycold.klar")" -lt $((CYCLES + 1)) ] && ok "counter-proof: without the release the radio does not come back $CYCLES times ($(registered "$D/cycold.klar") registrations)" \
    || bad "counter-proof: the kernel without the cell release survived all cycles"
[ "$(registered "$D/cycold.klar")" -eq 2 ] && ok "counter-proof: the table is full at the third registration" || bad "counter-proof: expected 2 registrations, got $(registered "$D/cycold.klar")"
fin
