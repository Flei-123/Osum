#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Unloading a Wi-Fi driver package while the stack has a link must not crash the kernel.
# Regression 11.12.2026: Lenovo panic in lkwifi.call1 right after `drvctl unload lkpi-rtw89`: iwlwifi and rtw89 never
# unregistered their lkwifi table, so the wlan task kept calling function pointers into the freed module.
# The package under test is the fake radio with its unregister call removed (like those two); only the kernel-side
# release in drvstore keeps the stack out of the freed code. Counter-proof: the same package on a kernel built
# without the fix (LKPI_UNLOAD_OLD_KERNEL, else built from the parent of the last commit that touched lkwifi.fi).
# Env: LKPI_UNLOAD_NEW_KERNEL (skip the kernel build), LKPI_UNLOAD_OLD_KERNEL, LKPI_UNLOAD_OUT (keep the serial logs).
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
keep() { [ -n "${LKPI_UNLOAD_OUT:-}" ] && mkdir -p "$LKPI_UNLOAD_OUT" && cp "$D"/*.klar "$LKPI_UNLOAD_OUT"/ 2>/dev/null; return 0; }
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
    fix=$(git log -n 1 --format=%H -- kernel/net/lkwifi.fi)
    git worktree add --detach "$D/old" "$fix^" > "$D/old-wt.txt" 2>&1 && build_kernel "$D/old" "$OLD_K"
    git worktree remove --force "$D/old" > /dev/null 2>&1
fi
[ -s "$OLD_K" ] && ok "kernel without the fix is available for the counter-proof" || { bad "old kernel"; tail -5 "$OLD_K.log" 2>/dev/null; fin; }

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
printf 'tiers=native+compat\n' > "$D/conf-both"
printf 'ssid OrientFake\npsk orient-fake-pw1\n' > "$D/good.conf"

mkimg() {
    local name=$1 pkg=$2 files="/lib/drivers/ /lib/drivers/$(basename "$2")/" f
    for f in $(ls "$pkg"); do files="$files /lib/drivers/$(basename "$pkg")/$f=$pkg/$f"; done
    bash tools/mkfsfi/mkfs.sh build "$D/d-$name.img" 20000 /lib/ \
        /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
        "/t/s.sh=$D/s.sh" "/etc/drvstore.conf=$D/conf-both" "/etc/wlan.conf=$D/good.conf" $files > "$D/mkfs-$name.txt" 2>&1 || tail -3 "$D/mkfs-$name.txt"
}
runvm() {
    local name=$1 kernel=$2
    timeout 300 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$kernel" -m 512 \
        -append "osum vfs nic script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot -nic none -device edu \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}
mkimg fix "$PK_NODETACH"; mkimg fixgood "$PK_GOOD"; mkimg old "$PK_NODETACH"
runvm fix "$NEW_K" & runvm fixgood "$NEW_K" & runvm old "$OLD_K" &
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
# Counter-proof: without the fix the stack runs into the freed module (the trace names lkwifi.invoke).
has "$D/old.klar" "lkpi: wifi fake radio registered" "counter-proof: the old kernel bound the same package before the unload"
has "$D/old.klar" "EXCEPTION" "counter-proof: the kernel without the fix takes an exception after the unload"
has "$D/old.klar" "lkwifi.invoke" "counter-proof: the fault is the call through the table of the unloaded driver"
fin
