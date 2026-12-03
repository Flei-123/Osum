#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/netsym/run.sh -- Wi-Fi bars in the tray and battery + network symbol on the lock screen, on the fake Intel adapter joined to
# the fake AP. Cases: tray (bars drawn), traymut (counter-proof: Wi-Fi symbol table row removed -> wired symbol, no bars),
# lock (battery from an ACPI fake + Wi-Fi level), locknobat (counter-proof: no battery table -> no battery tile).
#   bash tools/netsym/run.sh [<out dir>]
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
MAX_PARALLEL=3
TRAY_HALT=240
LOCK_HALT=200
LOCK_SETTLE=110
FIRMWARE_PATH=/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode
ADAPTER_WORDS="iwlfhtest iwlfhbind"
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

. tools/lib/firnenv.sh
mkdir -p "$OUT/blobs"
python3 -I tools/iwlfh/ref.py gen "$OUT/blobs" > "$OUT/blobs.log" 2>&1 || { bad "firmware reference blobs"; echo "NETSYM: $pass passed, $fail failed"; exit 1; }
printf 'ssid OrientFake\npsk orient-fake-pw1\n' > "$OUT/wlan.conf"
sed 's/@FULL@/5000/g; s/@STATE@/0/; s/@RATE@/0x200/; s/@REM@/2500/; s/@VOLT@/0x2A30/' tools/battery/asl/plain.asl > "$OUT/bat.asl"
( cd "$OUT" && iasl bat.asl > bat.iasl.txt 2>&1 ) || { bad "battery table does not compile"; echo "NETSYM: $pass passed, $fail failed"; exit 1; }

MUT="$OUT/mutant"
mkdir -p "$MUT"
cp -a kernel/user "$MUT/user"
python3 -I - "$MUT/user/netsym/symbols.fi" <<'PY'
import sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
anchor = "    if kind == KIND_WLAN {\n        column = 1\n    }\n"
if anchor not in text:
    sys.exit("mutant anchor missing")
open(path, "w", encoding="utf-8").write(text.replace(anchor, ""))
PY
[ $? -eq 0 ] || { bad "mutant anchor missing"; echo "NETSYM: $pass passed, $fail failed"; exit 1; }
if "$FIRNC" -c "$MUT/user/taskbar.fi" -o "$MUT/taskbar.o" > "$MUT/cc.log" 2>&1 \
   && ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$MUT/taskbar.elf" "$MUT/taskbar.o" 2>>"$MUT/cc.log"; then
    strip --strip-all "$MUT/taskbar.elf"
    ok "mutant taskbar (symbol table without the Wi-Fi column) builds"
else
    bad "mutant taskbar does not build: $(head -5 "$MUT/cc.log")"; echo "NETSYM: $pass passed, $fail failed"; exit 1
fi

tray_case() {
    local name=$1 builddir=$2
    local dir="$OUT/$name"
    mkdir -p "$dir"
    {
        echo "warte 12"
        echo "warteauf taskbar: icon field=net bars= || 200"
        echo "warte 6"
        echo "foto tray"
    } > "$dir.txt"
    EH_ETC_EXTRA="/etc/wlan.conf=$OUT/wlan.conf@0644" \
    EH_MKFS_EXTRA="/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ $FIRMWARE_PATH=$OUT/blobs/v7.bin" \
    DESIGNBUILD="$builddir" bash tools/design/eh6.sh "$dir" res=1280x800 accel=kvm tafel=nein \
        extra="$ADAPTER_WORDS" progs="desktop taskbar settings sh echo ls cat" halt=$TRAY_HALT drehbuch="$dir.txt" > "$OUT/$name.log" 2>&1
}

lock_case() {
    local name=$1 acpi=$2
    local dir="$OUT/$name" qargs=""
    [ "$acpi" = yes ] && qargs="-acpitable file=$OUT/bat.aml"
    printf 'wait %s\nphoto lock\n' "$LOCK_SETTLE" > "$dir.book"
    python3 -I - "$OUT" <<'PY'
import binascii, hashlib, sys
out = sys.argv[1]
salt = bytes(range(8))
key = hashlib.pbkdf2_hmac("sha256", b"geheim12", salt, 1024, 32)
record = "$osum1$1024$%s$%s" % (binascii.hexlify(salt).decode(), binascii.hexlify(key).decode())
open(out + "/shadow", "w").write("root:%s:0:0:99999:7:::\n" % record)
PY
    OSUM_ACCEL=kvm bash tools/alltag/build.sh "$dir" kbd=yes uitrace=yes warten=6 res=1280x800 uiscale=1 bloecke=32768 \
        extra="wigapp=/bin/lock wighalt=$LOCK_HALT acpiev $ADAPTER_WORDS" progs="lock theme sh echo ls cat" \
        xfile=/etc/shadow="$OUT/shadow" xfile=/etc/wallpaper=assets/wallpaper-sea.osym xfile=/etc/wlan.conf="$OUT/wlan.conf" \
        xdir=/lib/firmware xdir=/lib/firmware/intel xdir=/lib/firmware/intel/iwlwifi xfile="$FIRMWARE_PATH=$OUT/blobs/v7.bin" \
        qemu="$qargs" drive="$dir.book" > "$OUT/$name.log" 2>&1
}

MUT_BUILD="$OUT/build-mut"
tray_case tray "$DESIGNBUILD" &
wait
cp -a "$DESIGNBUILD" "$MUT_BUILD"
cp "$MUT/taskbar.elf" "$MUT_BUILD/taskbar.elf"
running=0
for spec in "traymut:tray" "lock:lock" "locknobat:lock"; do
    case "${spec%%:*}" in
        traymut) tray_case traymut "$MUT_BUILD" & ;;
        lock) lock_case lock yes & ;;
        locknobat) lock_case locknobat no & ;;
    esac
    running=$((running+1))
    if [ "$running" -ge "$MAX_PARALLEL" ]; then wait -n; running=$((running-1)); fi
done
wait

judge() {
    local name=$1 label=$2 expect=$3
    shift 3
    local line status
    line=$(python3 -I tools/netsym/check.py "$@")
    status=$?
    if [ "$expect" = green ] && [ $status -eq 0 ]; then ok "$label: $line"
    elif [ "$expect" = red ] && [ $status -ne 0 ]; then ok "$label: $line"
    else bad "$label: expected $expect ($line)"; fi
}

judge tray "tray, joined to the fake AP: four rising rounded bars drawn, shading matches the level" green tray "$OUT/tray/tray.ppm" "$OUT/tray/serial.txt"
judge traymut "counter-proof: without the Wi-Fi column the tray shows no bars" red tray "$OUT/traymut/tray.ppm" "$OUT/traymut/serial.txt"
judge lock "lock screen: battery tile + Wi-Fi level bottom right" green lock "$OUT/lock/lock.ppm" "$OUT/lock/serial.txt" "$OUT/locknobat/lock.ppm"
judge locknobat "counter-proof: no battery table -> no battery tile" red lock "$OUT/locknobat/lock.ppm" "$OUT/locknobat/serial.txt" "$OUT/locknobat/lock.ppm"

for n in tray traymut lock locknobat; do
    c=$(grep -acE 'CRASH|EXCEPTION' "$OUT/$n/serial.txt" 2>/dev/null; true)
    [ "${c:-0}" = 0 ] || bad "$n: crash lines $c"
done
echo "NETSYM: $pass passed, $fail failed"
[ "$fail" = 0 ]
