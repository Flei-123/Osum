#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Hot swap of the REAL iwlwifi package (8265 on the fake NIC, joined to the fake access point) must keep the machine alive
# and bring the link back: unload + load, then remove + install + load (the sequence that took the Surface offline on
# 12.12.2026 01:29 UTC). The unload.sh gate covers the kernel side with a fake radio; this one runs the driver's own exit and
# probe paths through the shim.
# Env: LKPI_IWL_KERNEL (skip the kernel build), LKPI_IWLSWAP_OUT (keep the serial log).
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
hasre() { grep -qaE -- "$2" "$1" && ok "$3" || bad "$3 -- /$2/ missing"; }
command -v qemu-system-x86_64 >/dev/null || { echo "LKPI-IWLSWAP: skipped, no qemu"; exit 0; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. tools/lib/firnenv.sh
. compat/linuxkpi/flags.sh
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
keep() {
    [ -n "${LKPI_IWLSWAP_OUT:-}" ] || return 0
    mkdir -p "$LKPI_IWLSWAP_OUT" && cp "$D"/*.klar "$LKPI_IWLSWAP_OUT"/ 2>/dev/null
    return 0
}
fin() { keep; echo "LKPI-IWLSWAP: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
FW_FILE="${IWL_FW_FILE:-$(bash compat/linuxkpi/fetch.sh fw-iwlwifi-8265 "$D/fw" 2>/dev/null)}"
[ -f "$FW_FILE" ] || { echo "LKPI-IWLSWAP: skipped, firmware not fetchable from sources.tsv"; exit 0; }
FW_NAME=$(basename "$FW_FILE")

bash compat/linuxkpi/iwlmod.sh "$D/m" > "$D/mod.txt" 2>&1 && ok "iwlwifi and shim build, closure ok, modules signed" || { bad "module build"; tail -5 "$D/mod.txt"; fin; }
FW_LINE=$(cat "$D/m/iwlwifi.fw")
PK=$(bash compat/linuxkpi/wifipack.sh "$D/m/linuxkpiwifi.omod" "$D/m/iwlwifi.omod" "$D/pk" lkpi-iwlwifi "pci 8086:24fd" "$FW_LINE" 2> "$D/pack.txt")
[ -f "$PK/driver.inf" ] && ok "store package built" || { bad "package"; cat "$D/pack.txt"; fin; }

PROGS="sh cat echo drvctl sleep ping"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/p.txt"; fin; }
if [ -n "${LKPI_IWL_KERNEL:-}" ]; then cp "$LKPI_IWL_KERNEL" "$D/k0.img"; ok "kernel supplied"; else
    ./tools/build-kernel.sh "$D/k0.img" --stufe 0 --testbed > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi

PKG_NAME=$(basename "$PK")
{
    echo 'echo ==START=='
    for i in 1 2 3 4 5 6 7 8 9 10; do echo 'sleep 5'; done
    echo 'cat /proc/wlan'
    echo 'ping -c 3 192.168.77.1'
    echo 'echo ==PING0=='
    # A process that stays pins frames, so the module reloads at a new address (same trick as unload.sh).
    echo 'drvctl unload lkpi-iwlwifi'
    echo 'echo ==UNLOADED1=='
    echo 'sleep 3'
    echo '/bin/sh -c "sleep 900 &"'
    echo 'drvctl load lkpi-iwlwifi'
    echo 'echo ==LOADED1=='
    for i in 1 2 3 4 5 6 7 8 9 10; do echo 'sleep 5'; done
    echo 'cat /proc/wlan'
    echo 'ping -c 3 192.168.77.1'
    echo 'echo ==PING1=='
    echo 'drvctl unload lkpi-iwlwifi'
    echo 'echo ==UNLOADED2=='
    echo 'drvctl remove lkpi-iwlwifi'
    echo 'echo ==REMOVED=='
    echo "drvctl install /t/pkg"
    echo 'echo ==INSTALLED=='
    echo '/bin/sh -c "sleep 901 &"'
    echo 'drvctl load lkpi-iwlwifi'
    echo 'echo ==LOADED2=='
    for i in 1 2 3 4 5 6 7 8 9 10; do echo 'sleep 5'; done
    echo 'cat /proc/wlan'
    echo 'ping -c 3 192.168.77.1'
    echo 'echo ==PING2=='
    echo 'echo ==END=='
} > "$D/s.sh"
printf 'tiers=native+compat\n' > "$D/conf-both"
printf 'ssid OrientFake\npsk orient-fake-pw1\n' > "$D/wlan-good.conf"

files="/lib/drivers/ /lib/firmware/ /lib/firmware/$FW_NAME=$FW_FILE /lib/drivers/$PKG_NAME/ /t/pkg/"
for f in $(ls "$PK"); do files="$files /lib/drivers/$PKG_NAME/$f=$PK/$f /t/pkg/$f=$PK/$f"; done
bash tools/mkfsfi/mkfs.sh build "$D/d-swap.img" 60000 /lib/ \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
    "/t/s.sh=$D/s.sh" "/etc/drvstore.conf=$D/conf-both" "/etc/wlan.conf=$D/wlan-good.conf" $files > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"
timeout 600 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$D/k0.img" -m 768 \
    -append "osum vfs nic fakewlan iwlcompat script=sh /t/s.sh;exit" \
    -serial "file:$D/o-swap.txt" -display none -no-reboot -nic user,model=e1000 -device edu \
    -drive "file=$D/d-swap.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$D/o-swap.txt" > "$D/swap.klar"

has "$D/swap.klar" "==PING0==" "boot: the script reached the first ping"
hasre "$D/swap.klar" 'unload lkpi-iwlwifi ok' "unload: the store answered ok"
has "$D/swap.klar" "==UNLOADED1==" "unload: the script continued"
has "$D/swap.klar" "==LOADED1==" "load: drvctl load returned"
has "$D/swap.klar" "==PING1==" "reload: the script reached the second ping"
has "$D/swap.klar" "==INSTALLED==" "install: the signed package was accepted again"
has "$D/swap.klar" "==LOADED2==" "second load: drvctl load returned"
has "$D/swap.klar" "==END==" "the script ran to the end"
hasnot "$D/swap.klar" "EXCEPTION" "no kernel exception"
hasnot "$D/swap.klar" "a command is already active" "the driver never sent a command while another was active"
hasnot "$D/swap.klar" "lkpi: double free" "shim heap reports no double free"
hasnot "$D/swap.klar" "free of unknown pointer" "shim heap reports no foreign pointer free"
reconnected=$(grep -acE '3 transmitted, [1-3] received' "$D/swap.klar")
[ "$reconnected" -eq 3 ] && ok "link: ping answered before the swap, after the reload and after remove+install+load" \
    || bad "link: $reconnected of 3 ping runs got a reply"
fin
