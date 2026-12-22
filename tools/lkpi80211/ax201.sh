#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
hasre() { grep -qaE -- "$2" "$1" && ok "$3" || bad "$3 -- /$2/ missing"; }
command -v qemu-system-x86_64 >/dev/null || { echo "LKPI-AX201: skipped, no qemu"; exit 0; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. tools/lib/firnenv.sh
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
fin() { echo "LKPI-AX201: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

bash compat/linuxkpi/iwlpkg-qu.sh "$D/pkg" > "$D/pkg.txt" 2>&1 && ok "Qu package builds from the pinned iwlwifi tree and firmware rows" || { bad "package build"; tail -5 "$D/pkg.txt"; fin; }
PK="$D/pkg/lkpi-iwlwifi"
INF="$PK/driver.inf"
[ "$(grep -c '^fw=' "$INF")" -eq 3 ] && ok "manifest pins three Qu firmware files" || bad "manifest fw lines"
for dev in a0f0 43f0 02f0; do has "$INF" "match=pci 8086:$dev" "manifest matches 8086:$dev"; done
has "$INF" "tier=compat" "package is tier compat"
for name in iwlwifi-Qu-b0-hr-b0-77.ucode iwlwifi-Qu-c0-hr-b0-77.ucode iwlwifi-QuZ-a0-hr-b0-77.ucode; do
    want=$(grep "^fw=$name:" "$INF" | cut -d: -f2)
    got=$(sha256sum "$D/pkg/firmware/$name" 2>/dev/null | cut -d' ' -f1)
    pin=$(awk -F'\t' -v n="$name" '$5==n {print $6}' compat/linuxkpi/sources.tsv)
    [ -n "$want" ] && [ "$want" = "$got" ] && [ "$want" = "$pin" ] && ok "$name: manifest, file and sources.tsv pin agree" || bad "$name pin mismatch"
done
for sym in iwl_pcie_ctxt_info_init iwl_txq_gen2_tx iwl_trans_pcie_gen2_start_fw iwl_pci_probe; do
    grep -qaF "$sym" "$PK/iwlwifi.omod" && ok "module carries $sym" || bad "module lacks $sym"
done
has "$PK/iwlwifi.omod" "reset_done %d" "module carries the non-MSI-X reset-done backport (compat/linuxkpi/patches/iwlwifi)"
has "$PK/iwlwifi.omod" "link cmd: " "module carries the LINK_CONFIG_CMD hex trace (patch 0002)"
has "$PK/iwlwifi.omod" "lkpi_irq_set_active" "module tells the shim when device interrupts are enabled (patch 0004)"
python3 -I - "$D/linkcmd.txt" <<'PY'
import struct, sys
cmd = bytearray(208)
struct.pack_into("<IIII", cmd, 0, 2, 0, 0, 0)
cmd[16:22] = bytes.fromhex("024c4b504901")
struct.pack_into("<I", cmd, 28, 1)
struct.pack_into("<HHBBH", cmd, 60, 15, 1023, 2, 1, 0)
struct.pack_into("<II", cmd, 136, 100, 0)
with open(sys.argv[1], "w") as out:
    for row in range(0, len(cmd), 16):
        out.write("[  1] 6/4 I mod: lkpi: link cmd: %s \n" % " ".join("%02x" % b for b in cmd[row:row + 16]))
PY
python3 -I tools/lkpi80211/linkcmd.py < "$D/linkcmd.txt" > "$D/linkcmd.out" 2>&1
has "$D/linkcmd.out" "action=2 link_id=0 mac_id=0 phy_id=0 modify_mask=0 active=1" "linkcmd.py decodes header fields of a synthetic dump"
has "$D/linkcmd.out" "bi=100 dtim_interval=0" "linkcmd.py decodes beacon timing at offset 136"
has "$D/linkcmd.out" "local_link_addr=02:4c:4b:50:49:01" "linkcmd.py decodes the link address"
has "$D/linkcmd.out" "ac0=cw=15/1023 aifsn=2 fifos=0x1 txop=0" "linkcmd.py decodes EDCA of AC 0"
head -c 600 "$D/linkcmd.txt" | python3 -I tools/lkpi80211/linkcmd.py > /dev/null 2>&1 && bad "linkcmd.py accepted a truncated dump" || ok "counter-proof: truncated dump is refused"

mkdir -p "$D/f1" "$D/f2"
awk -F'\t' 'BEGIN{OFS="\t"} $1=="fw-iwlwifi-qu-b0" {$6="0000000000000000000000000000000000000000000000000000000000000000"} {print}' compat/linuxkpi/sources.tsv > "$D/bad.tsv"
LKPI_SOURCES="$D/bad.tsv" bash compat/linuxkpi/fetch.sh fw-iwlwifi-qu-b0 "$D/f1" > "$D/fetch-bad.txt" 2>&1
[ $? -eq 3 ] && ok "counter-proof: firmware with a wrong pin is rejected by fetch" || bad "wrong pin accepted"
python3 -I tools/drvstore/mkpkg.py build "$D/five" --name five --module "$PK/iwlwifi.omod" --match "pci 8086:a0f0" \
    --fw "a.bin:$(printf '0%.0s' $(seq 64))" --fw "b.bin:$(printf '1%.0s' $(seq 64))" --fw "c.bin:$(printf '2%.0s' $(seq 64))" \
    --fw "d.bin:$(printf '3%.0s' $(seq 64))" --fw "e.bin:$(printf '4%.0s' $(seq 64))" > "$D/five.txt" 2>&1
[ $? -ne 0 ] && ok "counter-proof: a manifest with five fw lines is rejected" || bad "five fw lines accepted"

PROGS="sh cat echo drvctl sleep"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/p.txt"; fin; }
if [ -n "${LKPI_IWL_KERNEL:-}" ]; then cp "$LKPI_IWL_KERNEL" "$D/k0.img"; ok "kernel supplied"; else
    ./tools/build-kernel.sh "$D/k0.img" --stufe 0 --testbed > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
write_script() {
    {
        echo 'echo ==START=='
        for i in $(seq 1 "$2"); do echo 'sleep 5'; done
        echo 'echo ==WAITED=='
        echo 'cat /proc/drivers'
        echo 'cat /proc/wlan'
        echo 'drvctl list'
        echo 'echo ==END=='
    } > "$D/s-$1.sh"
}
write_script qu 6
write_script native 6
write_script slow 24
{
    echo 'echo ==START=='
    echo 'drvctl load lkpi-iwlwifi'
    for i in $(seq 1 24); do echo 'sleep 5'; done
    echo 'echo ==WAITED=='
    echo 'drvctl load lkpi-iwlwifi'
    echo 'cat /proc/drivers'
    echo 'echo ==END=='
} > "$D/s-race.sh"
printf 'tiers=native+compat\n' > "$D/conf-both"

mkimg() {
    local name=$1 f files="/lib/drivers/ /lib/firmware/ /lib/drivers/lkpi-iwlwifi/"
    for f in "$PK"/*; do files="$files /lib/drivers/lkpi-iwlwifi/$(basename "$f")=$f"; done
    for f in "$D"/pkg/firmware/*; do files="$files /lib/firmware/$(basename "$f")=$f"; done
    bash tools/mkfsfi/mkfs.sh build "$D/d-$name.img" 40000 --v3 /lib/ \
        /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
        "/t/s.sh=$D/s-$name.sh" "/etc/drvstore.conf=$D/conf-both" $files > "$D/mkfs-$name.txt" 2>&1 || tail -3 "$D/mkfs-$name.txt"
}
runvm() {
    local name=$1 words=$2 drive_opts=${3:-}
    timeout 300 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$D/k0.img" -m 768 \
        -append "osum vfs nic $words script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot -nic user,model=e1000 -device edu \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0$drive_opts" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}
SLOW_STICK_BPS=100000
mkimg qu
mkimg native
mkimg slow
mkimg race
runvm qu "fakewlan fakequ" &
runvm native "fakewlan fakequ iwlnative" &
runvm slow "fakewlan fakequ" ",throttling.bps-read=$SLOW_STICK_BPS" &
runvm race "fakewlan fakequ" ",throttling.bps-read=$SLOW_STICK_BPS" &
wait
for v in qu native slow race; do
    has "$D/$v.klar" "==END==" "$v: script ran to the end"
    hasnot "$D/$v.klar" "EXCEPTION" "$v: no kernel exception"
done
hasre "$D/qu.klar" 'pci: .* 8086:a0f0 class=02:80' "qu: the AX201 id is present"
has "$D/qu.klar" "iwl: no device" "qu: native iwl stands down for a Qu device"
hasnot "$D/qu.klar" "iwl: hw_rev" "qu: native iwl never probed the AX201"
for name in iwlwifi-Qu-b0-hr-b0-77.ucode iwlwifi-Qu-c0-hr-b0-77.ucode iwlwifi-QuZ-a0-hr-b0-77.ucode; do
    has "$D/qu.klar" "drvstore: fw ok $name" "qu: kernel served $name"
done
has "$D/qu.klar" "lkpi: iwl firmware 3 of 3 pinned files served" "qu: module holds the full firmware set"
has "$D/qu.klar" "lkpi: Intel(R) Wireless WiFi driver for Linux" "qu: real iwlwifi initialised"
hasre "$D/qu.klar" 'drvstore: bind lkpi-iwlwifi -> [0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f] 8086:a0f0' "qu: store binds lkpi-iwlwifi to the AX201"
bind_at=$(grep -an 'drvstore: bind lkpi-iwlwifi' "$D/qu.klar" | head -1 | cut -d: -f1)
shell_at=$(grep -an '^sh: ready' "$D/qu.klar" | head -1 | cut -d: -f1)
[ -n "$bind_at" ] && [ -n "$shell_at" ] && [ "$bind_at" -gt "$shell_at" ] && ok "qu: the compat bind runs after the shell is up" || bad "qu: compat bind at line '$bind_at' is not after the shell at '$shell_at'"
hasnot "$D/qu.klar" "init: step skip" "qu: no init step was skipped by the watchdog"
has "$D/qu.klar" "drvstore: late bound=" "qu: the late bind prints its own totals"
hasnot "$D/slow.klar" "init: step skip" "slow stick: the boot watchdog never skips the store init"
hasnot "$D/slow.klar" "module: fault" "slow stick: the call deadline never cuts a bind that is still reading firmware"
hasnot "$D/race.klar" "module: fault" "race: the call deadline never cuts a bind that is still reading firmware"
hasre "$D/slow.klar" 'drvstore: bind lkpi-iwlwifi -> [0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f] 8086:a0f0' "slow stick: the AX201 is still bound"
has "$D/slow.klar" "drvstore: late bound=" "slow stick: the late bind finished and printed its totals"
hasre "$D/slow.klar" 'store=on pkgs=1 valid=1 bound=[0-9]+ failed=[0-9]+' "slow stick: /proc/drivers counts the late bind"
hasnot "$D/slow.klar" "store=on pkgs=1 valid=1 bound=0 failed=0" "slow stick: bound/failed are not both zero"
has "$D/race.klar" "load lkpi-iwlwifi busy" "race: a manual load during the late bind is refused as busy"
has "$D/race.klar" "drvstore: late bound=" "race: the late bind still finishes and prints its totals"
[ "$(grep -ac 'drvstore: bind lkpi-iwlwifi' "$D/race.klar")" -eq 2 ] && ok "race: exactly the late bind and the retry after it bind the device" || bad "race: bind count $(grep -ac 'drvstore: bind lkpi-iwlwifi' "$D/race.klar")"
has "$D/race.klar" "load lkpi-iwlwifi failed" "race: a load after the late bind retries the device and reports the failed probe"
hasre "$D/native.klar" 'iwl: hw_rev=.* id=8086:a0f0' "iwlnative: own driver probes the AX201 again"
hasnot "$D/native.klar" "drvstore: bind lkpi-iwlwifi" "iwlnative: store does not bind the claimed AX201"
hasnot "$D/native.klar" "lkpi:" "iwlnative: the compat module never ran"
[ -z "${LKPI_AX201_OUT:-}" ] || { mkdir -p "$LKPI_AX201_OUT" && cp "$D"/*.klar "$LKPI_AX201_OUT"/; }
fin
