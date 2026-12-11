#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   [BAU=<dir from tools/usbimg/build.sh>] [BAU_FIXED=<dir>] [JARVIS_LIB=/root/jarvis/lib] bash tools/enroll2/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
export BOOT_KERNEL_COPY=1
. tools/lib/qemu.sh
. tools/bootloader/lib.sh
. tools/enroll2/lib.sh

JARVIS_LIB=${JARVIS_LIB:-/root/jarvis/lib}
for tool in qemu-system-x86_64 python3 curl sgdisk mcopy; do
    command -v "$tool" > /dev/null 2>&1 || { echo "ENROLL2: skipped, $tool missing"; exit 0; }
done

OUT=$(mktemp -d)
trap 'e2_stop_vms; e2_stop_bridge; rm -rf "$OUT"' EXIT
pass=0; fail=0
NAME=GATE-PC-7
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
OS_MAC_A=52:54:00:e2:00:01; OS_MAC_B=52:54:00:e2:00:02
TOKEN_ID_RE='^osum-[0-9a-f]{12}$'

echo "== 1. test bridge server (own token, own book) and the stick image"
e2_start_bridge && e2_ok "test bridge up: bridge_server.py behind the TLS front" || { e2_bad "test bridge did not start"; tail -5 "$OUT/server.log" "$OUT/port.log"; exit 1; }
e2_make_conf
BAU=${BAU:-}
if [ -z "$BAU" ]; then
    BAU="$OUT/bau"
    e2_build "$BAU" || { e2_bad "stick build failed"; tail -5 "$BAU.log"; exit 1; }
fi
STICK=$(ls "$BAU"/*usb*.img | head -1)
[ -s "$STICK" ] && e2_ok "stick built with enroll.token and without device.key" || e2_bad "no stick image"

echo "== 2. two VMs from one image: two identities, two LIVE names, both enrolled"
e2_live_boot "$STICK" a SERIAL-AAA1 "$OS_MAC_A"; e2_live_boot "$STICK" b SERIAL-BBB2 "$OS_MAC_B"
e2_wait_hosts '^LIVE-' 2 900 && e2_ok "both VMs appeared in the bridge book without a pairing code" || e2_bad "fewer than two enrolled devices"
LIVE_IDS=$(e2_ids_of '^LIVE-')
LIVE_NAMES=$(e2_book list | awk -F'\t' '$2 ~ /^LIVE-/ {print $2}' | sort)
echo "        book: $(e2_book list | tr '\t\n' ' |')"
[ "$(echo "$LIVE_IDS" | grep -cE "$TOKEN_ID_RE")" = 2 ] && e2_ok "two different device ids" || e2_bad "device ids: '$LIVE_IDS'"
[ "$(echo "$LIVE_NAMES" | grep -cE "$E2_NAME_RE")" = 2 ] && [ "$(echo "$LIVE_NAMES" | uniq | wc -l)" = 2 ] \
    && e2_ok "two different LIVE-<vendor>-<model>-<hw4> names" || e2_bad "live names: '$LIVE_NAMES'"
[ "$(e2_book list | awk -F'\t' '$2 ~ /^LIVE-/ && $4 == "gate-uid"' | wc -l)" = 2 ] \
    && e2_ok "both devices carry the token owner uid" || e2_bad "enroll uid missing"
grep -qa 'ENROLLED' "$OUT/server.log" && e2_ok "server log shows ENROLLED" || e2_bad "no ENROLLED line"
e2_stop_vms

echo "== 2b. same hardware with another MAC = same hw id and name; untouched QEMU MAC is never enrolled"
HW_IDS_AB=$(e2_book list | awk -F'\t' '$2 ~ /^LIVE-/ {print $5}' | sort)
[ "$(echo "$HW_IDS_AB" | grep -cE '^[0-9a-f]{8}$')" = 2 ] && [ "$(echo "$HW_IDS_AB" | uniq | wc -l)" = 2 ] \
    && e2_ok "both VMs report a different hardware id" || e2_bad "hardware ids: '$HW_IDS_AB'"
e2_live_boot "$STICK" c SERIAL-AAA1 52:54:00:e2:00:03; e2_live_boot "$STICK" d SERIAL-DDD4 52:54:00:12:34:56
e2_wait_hosts '^LIVE-' 3 900 && e2_ok "the rebooted machine enrolled again (new key)" || e2_bad "no third enrolled device"
e2_wait_line "$OUT/live-d.txt" '^jarvisd: device name ' 900 || e2_bad "default-MAC VM never started jarvisd"
sleep 40
[ "$(e2_book list | awk -F'\t' '$2 ~ /^LIVE-/ {print $5}' | sort -u | wc -l)" = 2 ] \
    && e2_ok "rebooted machine: same hardware id as before (2 ids for 3 devices)" || e2_bad "hw ids after reboot: $(e2_book list | tr '\t\n' ' |')"
[ "$(e2_book list | awk -F'\t' '$4 != "-"' | wc -l)" = 3 ] \
    && e2_ok "VM with the default QEMU MAC got no enrollment owner" || e2_bad "default-MAC VM was enrolled: $(e2_book list | tr '\t\n' ' |')"
e2_stop_vms

echo "== 3. install twice with the same typed name, restart from the disks"
bash tools/devname/disk.sh "$OUT/disk" > "$OUT/disk.log" 2>&1 || { e2_bad "foreign disk"; tail -3 "$OUT/disk.log"; }
cp "$OUT/disk/foreign.img" "$OUT/d1.img"; cp "$OUT/disk/foreign.img" "$OUT/d2.img"
e2_install "$BAU" "$OUT/d1.img" "$OUT/i1.txt" "$NAME" & I1=$!
e2_install "$BAU" "$OUT/d2.img" "$OUT/i2.txt" "$NAME" & I2=$!
wait "$I1" && e2_ok "install 1 finished" || e2_bad "install 1 did not finish"
wait "$I2" && e2_ok "install 2 finished" || e2_bad "install 2 did not finish"
for n in 1 2; do
    [ "$(e2_installed_mkfs "$OUT/d$n.img" cat /etc/jarvis/enroll.token | tr -d '\n\r ')" = "$(tr -d '\n\r ' < "$OUT/enroll.token")" ] \
        && e2_ok "disk $n holds the enroll.token" || e2_bad "disk $n has no enroll.token"
    e2_installed_has "$OUT/d$n.img" /etc/jarvis/device.key
    case $? in
        1) e2_ok "disk $n carries no device.key before its first boot" ;;
        0) e2_bad "disk $n carries a device.key from the stick" ;;
        *) e2_bad "disk $n: root partition not readable" ;;
    esac
done
e2_disk_boot "$OUT/d1.img" d1 DISK-SERIAL-1 52:54:00:e2:00:11; e2_disk_boot "$OUT/d2.img" d2 DISK-SERIAL-2 52:54:00:e2:00:12
e2_wait_hosts "^$NAME\$" 2 1500 && e2_ok "both installed systems announce '$NAME' and are enrolled" || e2_bad "installed systems did not both enroll with '$NAME'"
DISK_IDS=$(e2_ids_of "^$NAME\$")
[ "$(echo "$DISK_IDS" | grep -cE "$TOKEN_ID_RE")" = 2 ] && e2_ok "each installed system made its own key (two ids)" || e2_bad "disk ids: '$DISK_IDS'"
[ -z "$(comm -12 <(echo "$DISK_IDS") <(echo "$LIVE_IDS"))" ] && e2_ok "installed ids differ from the stick ids (device.key is new)" || e2_bad "an installed system reused a stick identity"
e2_stop_vms

echo "== 4. same name on a second device becomes NAME-2 in Jarvis"
if command -v node > /dev/null 2>&1 && [ -f "$JARVIS_LIB/bridgeEnroll.js" ]; then
    PLANNED=$(e2_book json | node "$E2_DIR/plan.mjs" "$JARVIS_LIB" | awk -F'\t' -v n="$NAME" '$2 ~ "^" n {print $2}' | sort | tr '\n' ' ')
    [ "$PLANNED" = "$NAME $NAME-2 " ] && e2_ok "planEnrollments names them '$NAME' and '$NAME-2'" || e2_bad "planned names: '$PLANNED'"
else
    e2_bad "node or $JARVIS_LIB/bridgeEnroll.js missing"
fi

echo "== 5. counter-proof: old build with a fixed device.key gives two machines one identity"
head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$OUT/fixed.key"; echo >> "$OUT/fixed.key"; chmod 600 "$OUT/fixed.key"
BAU_FIXED=${BAU_FIXED:-}
if [ -z "$BAU_FIXED" ]; then
    BAU_FIXED="$OUT/bau-fixed"
    e2_build "$BAU_FIXED" IMAGE_PROFILE=test JARVIS_DEVICE_KEY="$OUT/fixed.key" || { e2_bad "fixed-key build failed"; tail -5 "$BAU_FIXED.log"; }
fi
STICK_FIXED=$(ls "$BAU_FIXED"/*usb*.img 2>/dev/null | head -1)
KNOWN_IDS=$(e2_book list | cut -f1 | sort)
e2_live_boot "$STICK_FIXED" f1 SERIAL-FIX1 52:54:00:e2:00:21; e2_live_boot "$STICK_FIXED" f2 SERIAL-FIX2 52:54:00:e2:00:22
for tag in f1 f2; do e2_wait_line "$OUT/live-$tag.txt" '^jarvisd: device name ' 900 || e2_bad "fixed-key VM $tag never started jarvisd"; done
NEW_IDS=''
for _ in $(seq 1 90); do
    NEW_IDS=$(comm -13 <(echo "$KNOWN_IDS") <(e2_book list | cut -f1 | sort))
    [ -n "$NEW_IDS" ] && break
    sleep 10
done
sleep 20
NEW_IDS=$(comm -13 <(echo "$KNOWN_IDS") <(e2_book list | cut -f1 | sort))
[ "$(echo "$NEW_IDS" | grep -cE "$TOKEN_ID_RE")" = 1 ] \
    && e2_ok "counter-proof: the fixed key gave both VMs the same id ($NEW_IDS) -- the gate sees the old behaviour" \
    || e2_bad "counter-proof: expected one shared id, got '$NEW_IDS'"
e2_stop_vms

echo
echo "ENROLL2: $pass passed, $fail failed"
[ "$fail" = 0 ]
