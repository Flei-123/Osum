#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/netsym/run.sh -- Wi-Fi fan in the tray and battery + network symbol on the lock screen, on the fake Intel adapter joined to
# the fake AP. Cases: tray (fan drawn), traymut (counter-proof: Wi-Fi symbol table row removed -> wired symbol, no fan),
# lock and signin (battery from an ACPI fake; the lock and the sign-in screen show the same tile), locknobat and signinnobat
# (counter-proof: no battery table -> no battery tile). With a demo battery and volume the
# tray cases (tray scale 1, tray2 scale 2, tray3 scale 3, trayold = the fan a quarter cell low at scale 2 as counter-proof) also judge the fan's middle line against the
# speaker and the battery.
#   bash tools/netsym/run.sh [<out dir>]
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
export DESIGNBUILD="$OUT/build"
export OSUM_TESTBED=on
TRAY_HALT=240
LOCK_HALT=200
LOCK_SETTLE=40
FIRMWARE_PATH=/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode
ADAPTER_WORDS="iwlfhtest iwlfhbind nic wlanfirst wlanforce wfnoguard"
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

. tools/lib/firnenv.sh
mkdir -p "$OUT/blobs"
python3 -I tools/iwlfh/ref.py gen "$OUT/blobs" > "$OUT/blobs.log" 2>&1 || { bad "firmware reference blobs"; echo "NETSYM: $pass passed, $fail failed"; exit 1; }
printf 'ssid OrientFake\npsk orient-fake-pw1\n' > "$OUT/wlan.conf"
sed 's/@FULL@/5000/g; s/@STATE@/0/; s/@RATE@/0x200/; s/@REM@/2500/; s/@VOLT@/0x2A30/' tools/battery/asl/plain.asl > "$OUT/bat.asl"
( cd "$OUT" && iasl bat.asl > bat.iasl.txt 2>&1 ) || { bad "battery table does not compile"; echo "NETSYM: $pass passed, $fail failed"; exit 1; }

# Mutant taskbars: the tray is the same code with one fix taken out, built next to the real one.
mutate() {
    python3 -I - "$@" <<'PY'
import sys
path, anchor, replacement = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
if anchor not in text:
    sys.exit("mutant anchor missing in " + path)
open(path, "w", encoding="utf-8").write(text.replace(anchor, replacement))
PY
}
build_mutant() {
    local dir=$1 label=$2
    if "$FIRNC" -c "$dir/user/taskbar.fi" -o "$dir/taskbar.o" > "$dir/cc.log" 2>&1 \
       && ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$dir/taskbar.elf" "$dir/taskbar.o" 2>>"$dir/cc.log"; then
        strip --strip-all "$dir/taskbar.elf"
        ok "mutant taskbar ($label) builds"
    else
        bad "mutant taskbar ($label) does not build: $(head -5 "$dir/cc.log")"; echo "NETSYM: $pass passed, $fail failed"; exit 1
    fi
}
MUT="$OUT/mutant"
mkdir -p "$MUT"
cp -a kernel/user "$MUT/user"
mutate "$MUT/user/netsym/symbols.fi" "    if kind == KIND_WLAN {
        column = 1
    }
" "" || { bad "mutant anchor missing"; echo "NETSYM: $pass passed, $fail failed"; exit 1; }
build_mutant "$MUT" "symbol table without the Wi-Fi column"
# The fan off its middle line (as before the tray fix it sat ~3.5 px low): a quarter cell lower.
MUT_OLD="$OUT/mutant-old"
mkdir -p "$MUT_OLD"
cp -a kernel/user "$MUT_OLD/user"
mutate "$MUT_OLD/user/netsym/wifisym.fi" "0 as u32, x, y, size," "0 as u32, x, y + size / 4.0, size," \
    || { bad "old-glyph mutant anchor missing"; echo "NETSYM: $pass passed, $fail failed"; exit 1; }
build_mutant "$MUT_OLD" "Wi-Fi fan below the middle line"

# tray_case <name> <build dir> [uiscale] [resolution]: with tray_demo the bar also carries the speaker and the battery picture.
tray_case() {
    local name=$1 builddir=$2 scale=${3:-1} res=${4:-1280x800}
    local dir="$OUT/$name"
    mkdir -p "$dir"
    {
        echo "warte 12"
        echo "warteauf taskbar: icon field=net level= || 200"
        echo "warte 6"
        echo "foto tray"
    } > "$dir.txt"
    DESIGNBUILD="$builddir" AUDIT_PROC=1 \
    AUDIT_MKFS_EXTRA="/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ $FIRMWARE_PATH=$OUT/blobs/v7.bin /etc/wlan.conf=$OUT/wlan.conf@0644" \
        bash tools/design/audit.sh "$dir" accel=kvm uitrace=yes fs=an extra="$ADAPTER_WORDS" \
        res=$res uiscale=$scale tbextra="tray_demo=101;tray_demochg=0" halt=$TRAY_HALT drehbuch="$dir.txt" > "$OUT/$name.log" 2>&1
}

# lock_case <name> <program> <battery: yes|no>
lock_case() {
    local name=$1 program=$2 acpi=$3
    local dir="$OUT/$name" qargs=""
    [ "$acpi" = yes ] && qargs="-acpitable file=$OUT/bat.aml"
    printf 'warte %s\nfoto lock\n' "$LOCK_SETTLE" > "$dir.book"
    python3 -I - "$OUT" <<'PY'
import binascii, hashlib, sys
out = sys.argv[1]
salt = bytes(range(8))
key = hashlib.pbkdf2_hmac("sha256", b"geheim12", salt, 1024, 32)
record = "$osum1$1024$%s$%s" % (binascii.hexlify(salt).decode(), binascii.hexlify(key).decode())
open(out + "/shadow", "w").write("root:%s:0:0:99999:7:::\n" % record)
PY
    OSUM_ACCEL=kvm bash tools/alltag/build.sh "$dir" kbd=yes uitrace=yes warten=6 res=1280x800 uiscale=1 bloecke=32768 \
        extra="wigapp=/bin/$program wighalt=$LOCK_HALT acpiev" progs="$program theme sh echo ls cat" \
        xfile=/etc/shadow="$OUT/shadow" xfile=/etc/wallpaper=assets/wallpaper-sea.jpg \
        qemu="$qargs" drive="$dir.book" > "$OUT/$name.log" 2>&1
}

MUT_BUILD="$OUT/build-mut"
OLD_BUILD="$OUT/build-old"
tray_case tray "$DESIGNBUILD" &
wait
cp -a "$DESIGNBUILD" "$MUT_BUILD"
cp "$MUT/taskbar.elf" "$MUT_BUILD/taskbar.elf"
cp -a "$DESIGNBUILD" "$OLD_BUILD"
cp "$MUT_OLD/taskbar.elf" "$OLD_BUILD/taskbar.elf"
tray_case traymut "$MUT_BUILD" &
tray_case trayold "$OLD_BUILD" 2 &
tray_case tray2 "$DESIGNBUILD" 2 &
# Scale 3 (Surface) gets the larger screen the startlogo gate uses, so the bar keeps its usual room.
tray_case tray3 "$DESIGNBUILD" 3 2496x1664 &
lock_case lock lock yes
lock_case locknobat lock no
lock_case signin glogin yes
lock_case signinnobat glogin no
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

judge tray "tray, joined to the fake AP: dot and three arcs drawn, shading matches the level" green tray "$OUT/tray/tray.ppm" "$OUT/tray/serial.txt"
judge traymut "counter-proof: without the Wi-Fi column the tray shows no fan" red tray "$OUT/traymut/tray.ppm" "$OUT/traymut/serial.txt"
judge tray "tray scale 1: fan, speaker and battery share one middle line, height and stroke" green inks "$OUT/tray/tray.ppm" "$OUT/tray/serial.txt" 1
judge tray2 "tray scale 2: fan, speaker and battery share one middle line, height and stroke" green inks "$OUT/tray2/tray.ppm" "$OUT/tray2/serial.txt" 2
judge tray3 "tray scale 3: fan, speaker and battery share one middle line, height and stroke" green inks "$OUT/tray3/tray.ppm" "$OUT/tray3/serial.txt" 3
judge trayold "counter-proof: the fan sits below its middle line" red inks "$OUT/trayold/tray.ppm" "$OUT/trayold/serial.txt" 2
judge lock "lock screen: battery tile bottom right" green lock "$OUT/lock/lock.ppm" "$OUT/lock/serial.txt" "$OUT/locknobat/lock.ppm"
judge locknobat "counter-proof: no battery table -> no battery tile" red lock "$OUT/locknobat/lock.ppm" "$OUT/locknobat/serial.txt" "$OUT/locknobat/lock.ppm"
judge signin "sign-in screen: battery tile bottom right" green lock "$OUT/signin/lock.ppm" "$OUT/signin/serial.txt" "$OUT/signinnobat/lock.ppm"
judge signinnobat "counter-proof: no battery table -> no battery tile on the sign-in screen" red lock "$OUT/signinnobat/lock.ppm" "$OUT/signinnobat/serial.txt" "$OUT/signinnobat/lock.ppm"

for n in tray tray2 tray3 traymut trayold lock locknobat signin signinnobat; do
    c=$(grep -acE 'CRASH|EXCEPTION' "$OUT/$n/serial.txt" 2>/dev/null; true)
    [ "${c:-0}" = 0 ] || bad "$n: crash lines $c"
done
echo "NETSYM: $pass passed, $fail failed"
[ "$fail" = 0 ]
