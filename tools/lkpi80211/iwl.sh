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
command -v qemu-system-x86_64 >/dev/null || { echo "LKPI-IWL: skipped, no qemu"; exit 0; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. tools/lib/firnenv.sh
. compat/linuxkpi/flags.sh
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
keep() {
    [ -n "${LKPI_IWL_OUT:-}" ] || return 0
    mkdir -p "$LKPI_IWL_OUT" && cp "$D"/*.klar "$LKPI_IWL_OUT"/ 2>/dev/null
    return 0
}
fin() { keep; echo "LKPI-IWL: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
FW_FILE="${IWL_FW_FILE:-$(bash compat/linuxkpi/fetch.sh fw-iwlwifi-8265 "$D/fw" 2>/dev/null)}"
[ -f "$FW_FILE" ] || { echo "LKPI-IWL: skipped, firmware not fetchable from sources.tsv"; exit 0; }
FW_NAME=$(basename "$FW_FILE")

bash compat/linuxkpi/iwlmod.sh "$D/m" > "$D/mod.txt" 2>&1 && ok "iwlwifi (67 units) and shim build, closure ok, modules signed" || { bad "module build"; tail -5 "$D/mod.txt"; fin; }
FW_LINE=$(cat "$D/m/iwlwifi.fw")
PK_NATIVE=$(bash compat/linuxkpi/wifipack.sh "$D/m/linuxkpiwifi.omod" "$D/m/iwlwifi.omod" "$D/pk-native" lkpi-iwlwifi "pci 8086:24fd" "$FW_LINE" 2> "$D/pack-native.txt")
PK_LOAD=$(bash compat/linuxkpi/wifipack.sh "$D/m/linuxkpiwifi.omod" "$D/m/iwlwifi.omod" "$D/pk-load" lkpi-iwlload "pci 1234:11e8" "$FW_LINE" 2> "$D/pack-load.txt")
[ -f "$PK_NATIVE/driver.inf" ] && [ -f "$PK_LOAD/driver.inf" ] && ok "store packages built (8265 match, edu match for the load test)" || { bad "packages"; cat "$D/pack-native.txt"; fin; }
grep -qF "fw=$FW_LINE" "$PK_NATIVE/driver.inf" && ok "manifest pins the 8265 firmware by sha256" || bad "manifest firmware line"
FILE_SIZE=$(stat -c %s "$PK_NATIVE/iwlwifi.omod")
[ "$FILE_SIZE" -gt 524288 ] && ok "driver module is $FILE_SIZE bytes, above the old 512 KiB loader limit" || bad "module no longer above the old limit ($FILE_SIZE)"

PROGS="sh cat echo drvctl sleep ping wlanctl"
REJOINS=10
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/p.txt"; fin; }
if [ -n "${LKPI_IWL_KERNEL:-}" ]; then cp "$LKPI_IWL_KERNEL" "$D/k0.img"; ok "kernel supplied"; else
    ./tools/build-kernel.sh "$D/k0.img" --stufe 0 --testbed > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
{
    echo 'echo ==START=='
    for i in 1 2 3 4 5 6; do echo 'sleep 5'; done
    echo 'echo ==WAITED=='
    echo 'cat /proc/drivers'
    echo 'cat /proc/wlan'
    echo 'drvctl list'
    echo 'echo ==END=='
} > "$D/s.sh"
{
    echo 'echo ==START=='
    for i in 1 2 3 4 5 6 7 8 9 10; do echo 'sleep 5'; done
    echo 'echo ==WAITED=='
    echo 'cat /proc/wlan'
    echo 'ping -c 3 192.168.77.1'
    echo 'echo ==PING=='
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$D/s-join.sh"
{
    echo 'echo ==START=='
    for i in 1 2 3 4 5 6 7 8 9 10; do echo 'sleep 5'; done
    echo 'ping -c 24 192.168.77.1'
    echo 'echo ==PINGS=='
    echo 'ping -c 3 192.168.77.1'
    echo 'echo ==AFTER=='
    echo 'cat /proc/wlan'
    echo 'echo ==END=='
} > "$D/s-rekey.sh"
{
    echo 'echo ==START=='
    printf 'sleep 25\ncat /proc/meminfo\n'
    for ((i=0; i<REJOINS; i++)); do printf 'wlanctl radio off\nsleep 1\nwlanctl radio on\nsleep 7\n'; done
    printf 'cat /proc/meminfo\nping -c 3 192.168.77.1\n'
    echo 'echo ==END=='
} > "$D/s-rejoin.sh"
printf 'tiers=native+compat\n' > "$D/conf-both"
printf 'ssid OrientFake\npsk orient-fake-pw1\n' > "$D/wlan-good.conf"
printf 'ssid OrientFake\npsk wrong-passphrase\n' > "$D/wlan-bad.conf"

mkimg() {
    local name=$1 pkg=$2 script=${3:-$D/s.sh} wlanconf=${4:-} f files="/lib/drivers/ /lib/firmware/ /lib/firmware/$FW_NAME=$FW_FILE /lib/drivers/$(basename "$2")/"
    for f in $(ls "$pkg"); do files="$files /lib/drivers/$(basename "$pkg")/$f=$pkg/$f"; done
    bash tools/mkfsfi/mkfs.sh build "$D/d-$name.img" 40000 /lib/ \
        /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
        "/t/s.sh=$script" "/etc/drvstore.conf=$D/conf-both" ${wlanconf:+"/etc/wlan.conf=$wlanconf"} $files > "$D/mkfs-$name.txt" 2>&1 || tail -3 "$D/mkfs-$name.txt"
}
runvm() {
    local name=$1 words=$2 net=$3
    timeout 400 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$D/k0.img" -m 768 \
        -append "osum vfs nic $words script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot $net -device edu \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}
mkimg native "$PK_NATIVE"
mkimg compat "$PK_NATIVE"
mkimg load "$PK_LOAD"
mkimg joinok "$PK_NATIVE" "$D/s-join.sh" "$D/wlan-good.conf"
mkimg joinbad "$PK_NATIVE" "$D/s-join.sh" "$D/wlan-bad.conf"
mkimg joinnative "$PK_NATIVE" "$D/s-join.sh" "$D/wlan-good.conf"
mkimg rekey "$PK_NATIVE" "$D/s-rekey.sh" "$D/wlan-good.conf"
mkimg fwassert "$PK_NATIVE" "$D/s-join.sh" "$D/wlan-good.conf"
mkimg rejoin "$PK_NATIVE" "$D/s-rejoin.sh" "$D/wlan-good.conf"
runvm native "fakewlan" "-nic user,model=e1000" &
runvm compat "fakewlan iwlcompat" "-nic user,model=e1000" &
runvm load "" "-nic none" &
runvm joinok "fakewlan iwlcompat" "-nic user,model=e1000" &
runvm joinbad "fakewlan iwlcompat" "-nic user,model=e1000" &
runvm joinnative "fakewlan" "-nic user,model=e1000" &
# The fake access point sends a group rekey after ten data frames (the real AX201 sees one every ~600 s): the new GTK goes
# through set_key while traffic flows. Green on the old shim too: the bed answers commands at once, so it guards the rekey
# path, it does not reproduce the nested-command warning (that one has host mutants in run.sh).
runvm rekey "fakewlan iwlcompat fakerekey" "-nic user,model=e1000" &
# The firmware asserts once, on the first scan.
runvm fwassert "fakewlan iwlcompat iwlscanassert" "-nic user,model=e1000" &
runvm rejoin "fakewlan iwlcompat" "-nic user,model=e1000" &
wait

for v in native compat load joinok joinbad joinnative rekey fwassert rejoin; do
    has "$D/$v.klar" "==END==" "$v: script ran to the end"
    hasnot "$D/$v.klar" "EXCEPTION" "$v: no kernel exception"
done
hasre "$D/native.klar" 'iwl: .*id=8086:24fd' "native: own iwl driver probes the 8265"
hasnot "$D/native.klar" "drvstore: bind lkpi-iwlwifi" "native: store does not bind a second driver to the claimed 8265"
hasnot "$D/native.klar" "lkpi:" "native: the compat module never ran"
hasre "$D/compat.klar" 'iwl: no device' "compat: word iwlcompat makes the native driver stand down"
hasnot "$D/compat.klar" "iwl: hw_rev" "compat: native driver never probed the 8265"
hasre "$D/compat.klar" 'drvstore: bind lkpi-iwlwifi -> [0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f] 8086:24fd ok' "compat: store binds lkpi-iwlwifi to the 8265 and the real iwl_pci_probe returns ok"
hasnot "$D/compat.klar" "probe failed" "compat: real probe reports no failure"
has "$D/compat.klar" "drvstore: fw ok $FW_NAME" "compat: firmware served to the real driver"
hasre "$D/compat.klar" 'auto=[a-z-]+ rc=-?[0-9]+ tries=[0-9]+ driver=bound' "compat: wlan stack drives the radio of the real driver (RT firmware up, interface added)"
hasnot "$D/compat.klar" "Add internal station failed" "compat: SCD_QUEUE_CFG and ADD_STA answered, no restart loop"
hasnot "$D/compat.klar" "fakefw: scd bad" "compat: queue config read through the wide header"
hasnot "$D/compat.klar" "lkpi: double free" "compat: shim heap reports no double free in the run"
hasnot "$D/compat.klar" "free of unknown pointer" "compat: shim heap reports no foreign pointer free"
hasnot "$D/compat.klar" "radio not registered" "compat: ieee80211_register_hw reached and glue attached"
hasre "$D/compat.klar" 'net OrientFake ch=6 sec=wpa2' "compat: real driver scan returns the fake access point"
hasre "$D/compat.klar" 'net CafeOpen ch=1 sec=open' "compat: real driver scan returns the open network"
hasnot "$D/compat.klar" "wifi op 3 failed" "compat: add_interface accepted"
hasre "$D/joinok.klar" 'fakeap: auth' "join: auth frame of the real driver reaches the fake access point on its management queue"
hasre "$D/joinok.klar" 'fakeap: assoc' "join: association request reaches the fake access point"
hasnot "$D/joinok.klar" "fakefw: tx bad" "join: every TX descriptor of the real driver passes the fake firmware checks"
has "$D/joinok.klar" "fakeap: m4 ok" "join: four-way handshake completes with the real driver's data frames"
hasnot "$D/joinok.klar" "wifi op 7 failed" "join: channel context accepted"
hasre "$D/joinok.klar" '3 transmitted, [1-3] received' "join: WPA2 handshake, DHCP and ping through the real driver"
hasre "$D/joinok.klar" 'link losses=0' "join: link stays up"
hasre "$D/joinok.klar" 'lkpi: AP caps ht [01] vht [01] nss [1-8] rates 0x[0-9a-f]+ ch [0-9]+' "join: the shim handed the AP's rates and caps to the driver before ASSOC"
has "$D/rekey.klar" "fakeap: rekey m1" "rekey: the access point started the group handshake"
has "$D/rekey.klar" "fakeap: rekey ok" "rekey: message 2 sent through the real driver passes the access point's MIC check"
hasre "$D/rekey.klar" ' rekey=1 rekeybad=0' "rekey: /proc/wlan counts one accepted rekey"
hasnot "$D/rekey.klar" "a command is already active" "rekey: the driver never sent a command while another was active"
hasre "$D/rekey.klar" '3 transmitted, [1-3] received' "rekey: ping still works after the new group key"
has "$D/joinbad.klar" "3 transmitted, 0 received" "join: wrong passphrase gives no ping replies"
hasre "$D/joinbad.klar" 'fakeap: m2 badmic' "join: the access point rejects the handshake made with the wrong passphrase"
hasnot "$D/joinbad.klar" "fakefw: tx bad" "join: every TX descriptor stays well formed while the driver tries again and again"
hasnot "$D/joinbad.klar" "restart requested by the driver" "join: leaving after the bad join does not cost a firmware restart"
joins=$(grep -ac 'fakeap: m4 ok' "$D/rejoin.klar")
[ "$joins" -gt "$REJOINS" ] && ok "rejoin: $joins joins with $REJOINS times radio off and on" || bad "rejoin: $joins joins, want $((REJOINS + 1))"
hasnot "$D/rejoin.klar" "restart requested by the driver" "rejoin: no leave costs a firmware restart"
hasnot "$D/rejoin.klar" "frame on invalid queue" "rejoin: the driver reads every receive buffer once"
hasre "$D/rejoin.klar" '3 transmitted, [1-3] received' "rejoin: ping works after the last join"
lost=$(grep -aoE '^FramesFree: +[0-9]+' "$D/rejoin.klar" | awk '{if (NR == 1) first = $2; last = $2} END {print first - last}')
[ "${lost:-9999}" -le 64 ] && ok "rejoin: the joins keep no memory ($lost frames)" || bad "rejoin: ${lost:-no} frames lost"
hasre "$D/fwassert.klar" 'lkpi: restart attempt 1 rc 0' "restart: after the firmware assert the shim starts the driver again"
hasnot "$D/fwassert.klar" "restart attempt 2 rc" "restart: the first attempt succeeds (the vif stays visible to the driver while it is added again)"
has "$D/fwassert.klar" "fakeap: m4 ok" "restart: the driver joins the network afterwards"
hasre "$D/fwassert.klar" '3 transmitted, [1-3] received' "restart: DHCP and ping work afterwards"
hasnot "$D/joinnative.klar" "fakeap: auth" "control: without iwlcompat the real driver is absent, so no auth frame reaches the fake access point"
hasnot "$D/joinnative.klar" "lkpi:" "control: without iwlcompat the compat module never ran"
has "$D/load.klar" "drvstore: fw ok $FW_NAME" "load: kernel served the pinned firmware to the module"
hasnot "$D/load.klar" "drvstore: fw error" "load: no firmware error"
hasnot "$D/load.klar" "module: too big" "load: loader accepts the module above 512 KiB"
fin
