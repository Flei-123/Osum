#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
export OSUM_TESTBED=on
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
MAX_PARALLEL=3
HALT_SECONDS=200
HOT_HALT_SECONDS=460
HOT_WAIT=420
HOT_SETTLE=6
# The default 28 MB image has only ~230 KB free; the mutant settings.elf copies (plain firnc -c build) are
# ~260 KB bigger than the real one and made mkfs fail with "disk is full".
DISK_BLOCKS=114688
PAGE_WAIT=120
PAGE_SETTLE=6
WIDE_RES=1920x1080
NARROW_RES=1280x800
FIRMWARE_PATH=/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode
ADAPTER_WORDS="iwlfhtest iwlfhbind nic wlanfirst wlanforce wfnoguard"
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

. tools/lib/firnenv.sh
mkdir -p "$OUT/blobs"
if ! python3 -I tools/iwlfh/ref.py gen "$OUT/blobs" > "$OUT/blobs.log" 2>&1; then
    bad "firmware reference blobs"; echo "SETTINGSWIFI: $pass passed, $fail failed"; exit 1
fi
# build_mutant <dir> <label> <file below kernel/user>: copies kernel/user, applies the python patch on stdin
# to that file and builds settings.elf from the copy; the patch must really change the file.
build_mutant() {
    local dir=$1 label=$2 rel=$3
    mkdir -p "$dir"
    cp -a kernel/user "$dir/user"
    if ! python3 -I - "$dir/user/$rel" || cmp -s "kernel/user/$rel" "$dir/user/$rel"; then
        bad "$label: mutant source is identical to the real source"; return 1
    fi
    if "$FIRNC" -c "$dir/user/settings.fi" -o "$dir/settings.o" > "$dir/cc.log" 2>&1 \
       && ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$dir/settings.elf" "$dir/settings.o" 2>>"$dir/cc.log"; then
        strip --strip-all "$dir/settings.elf"
        ok "$label builds"
    else
        bad "$label does not build: $(head -5 "$dir/cc.log")"; return 1
    fi
}
stop() { echo "SETTINGSWIFI: $pass passed, $fail failed"; exit 1; }

MUT="$OUT/mutant"
build_mutant "$MUT" "mutant settings (Wi-Fi fields without the adapter condition)" settings.d/builtin.settings <<'PY' || stop
import sys
source = sys.argv[1]
text = open(source, encoding="utf-8").read()
condition = "when wifi-adapter\n"
if condition not in text:
    sys.exit("mutant anchor missing")
open(source, "w", encoding="utf-8").write(text.replace(condition, ""))
PY

HOT_MUT="$OUT/hotmutant"
build_mutant "$HOT_MUT" "hotplug mutant settings (no Wi-Fi poll)" settings/setpoll.fi <<'PY' || stop
import sys
source = sys.argv[1]
text = open(source, encoding="utf-8", errors="surrogateescape").read()
call = "setwifi.tick(ulib.sys(ulib.SYS_SYSINFO, ulib.I_TICKS, 0, 0))"
if call not in text:
    sys.exit("hot mutant anchor missing")
open(source, "w", encoding="utf-8", errors="surrogateescape").write(text.replace(call, "false"))
PY

# Old behaviour: a free-width manifest field keeps its zero width instead of filling the row.
WPW_MUT="$OUT/wpwmutant"
build_mutant "$WPW_MUT" "field-width mutant settings (no fill_row)" settings/setsyspkg.fi <<'PY' || stop
import sys
source = sys.argv[1]
text = open(source, encoding="utf-8").read()
fill = "        if fuiscene.is_row(parent) {\n            fuiscene.fill_row(n_e, field_min_w(bw))\n        }\n"
if fill not in text:
    sys.exit("field-width mutant anchor missing")
open(source, "w", encoding="utf-8").write(text.replace(fill, ""))
PY

if python3 -I tools/settingswifi/ids.py . > "$OUT/ids.log" 2>&1; then
    ok "Wi-Fi bindings: pass/scan/connect/nets/presets/about ids and buffers line up with the adapter tables"
else
    bad "Wi-Fi bindings do not line up with the adapter tables: $(head -3 "$OUT/ids.log" | tr '\n' ' ')"
fi
if python3 -I tools/settingswifi/ids.py . 1 > /dev/null 2>&1; then
    bad "counter-probe: shifted binding indexes were accepted"
else
    ok "counter-probe: shifted binding indexes are rejected (Connect would trigger Refresh)"
fi

run_case() {
    local name=$1 scale=$2 res=$3 builddir=${4:-$DESIGNBUILD} adapter=${5:-no}
    local yres=${res#*x} halt=$HALT_SECONDS
    [ "$adapter" != no ] && halt=$HOT_HALT_SECONDS
    local extra_arg=() mkfs_extra="/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/"
    if [ "$adapter" = yes ]; then
        extra_arg=("extra=$ADAPTER_WORDS")
        mkfs_extra="$mkfs_extra $FIRMWARE_PATH=$OUT/blobs/v7.bin"
    elif [ "$adapter" = hot ]; then
        extra_arg=("extra=wlanhot $ADAPTER_WORDS")
        mkfs_extra="$mkfs_extra $FIRMWARE_PATH=$OUT/blobs/v7.bin"
    fi
    local dir="$OUT/$name" dreh="$OUT/$name.txt"
    mkdir -p "$dir"
    {
        echo "warte 12"
        echo "klick 24,$((yres-20))"; echo "warte 3"
        echo "klickauf start_Settings"; echo "warte 12"
        echo "warteauf settings: nav route=settings://personalization page=0 || 90"
        echo "taste ctrl-f"; echo "tippe wireless"; echo "warte 3"
        echo "taste ret"
        echo "warteauf settings: nav route=settings://network/wifi || $PAGE_WAIT"; echo "warte $PAGE_SETTLE"
        if [ "$adapter" = hot ]; then
            echo "foto hot0"
            echo "warteauf wlanhot: appear || $HOT_WAIT"; echo "warte $HOT_SETTLE"
            echo "foto hot1"
            echo "warteauf wlanhot: gone || $HOT_WAIT"; echo "warte $HOT_SETTLE"
            echo "foto hot2"; echo "warte 20"; echo "foto hot3"
        else
            echo "foto wifi"
        fi
    } > "$dreh"
    DESIGNBUILD="$builddir" AUDIT_PROC=1 AUDIT_DISK_BLOCKS=$DISK_BLOCKS AUDIT_MKFS_EXTRA="$mkfs_extra" \
        bash tools/design/audit.sh "$dir" accel=kvm uitrace=yes fs=an "${extra_arg[@]}" uiscale="$scale" res="$res" halt=$halt drehbuch="$dreh" > "$OUT/$name.audit.log" 2>&1
}

MUT_BUILD="$OUT/build-mut"
run_case real1 1 $NARROW_RES
cp -a "$DESIGNBUILD" "$MUT_BUILD"
cp "$MUT/settings.elf" "$MUT_BUILD/settings.elf"
HOT_MUT_BUILD="$OUT/build-hotmut"
cp -a "$DESIGNBUILD" "$HOT_MUT_BUILD"
cp "$HOT_MUT/settings.elf" "$HOT_MUT_BUILD/settings.elf"
WPW_MUT_BUILD="$OUT/build-wpwmut"
cp -a "$DESIGNBUILD" "$WPW_MUT_BUILD"
cp "$WPW_MUT/settings.elf" "$WPW_MUT_BUILD/settings.elf"
SLOW=(
    "real2 2 $WIDE_RES $DESIGNBUILD no"
    "adapter1 1 $NARROW_RES $DESIGNBUILD yes"
    "adapter2 2 $WIDE_RES $DESIGNBUILD yes"
    "mut1 1 $NARROW_RES $MUT_BUILD no"
    "hot1 1 $NARROW_RES $DESIGNBUILD hot"
    "hot2 2 $WIDE_RES $DESIGNBUILD hot"
    "muthot1 1 $NARROW_RES $HOT_MUT_BUILD hot"
    "mutwpw1 1 $NARROW_RES $WPW_MUT_BUILD hot"
)
running=0
for spec in "${SLOW[@]}"; do
    run_case $spec &
    running=$((running+1))
    if [ "$running" -ge "$MAX_PARALLEL" ]; then wait -n; running=$((running-1)); fi
done
wait

judge() {
    local name=$1 kind=$2 label=$3 expect=$4 photo=${5:-wifi}
    local shot="$OUT/$name/$photo.ppm"
    if [ ! -f "$shot" ]; then bad "$label: no screenshot ($name/$photo)"; return; fi
    local line status
    line=$(python3 -I tools/settingswifi/check.py "$kind" "$shot")
    status=$?
    if [ "$expect" = green ] && [ $status -eq 0 ]; then ok "$label: $line"
    elif [ "$expect" = red ] && [ $status -ne 0 ]; then ok "$label: $line"
    else bad "$label: expected $expect ($line)"; fi
}

judge real1 noadapter "no adapter, scale 1: message shown, Refresh and Connect hidden" green
judge real2 noadapter "no adapter, scale 2: message shown, Refresh and Connect hidden" green
judge adapter1 adapter "with adapter, scale 1: Refresh and Connect shown, no message" green
judge adapter2 adapter "with adapter, scale 2: Refresh and Connect shown, no message" green
judge mut1 noadapter "counter-probe: old always-on buttons without adapter" red

judge hot1 noadapter "hotplug scale 1, before the adapter appears: message shown, buttons hidden" green hot0
judge hot1 adapter "hotplug scale 1, adapter appeared while the page is open: buttons shown, message gone" green hot1
judge hot1 noadapter "hotplug scale 1, adapter vanished while the page is open: message back, buttons hidden" green hot2
judge hot2 noadapter "hotplug scale 2, before the adapter appears: message shown, buttons hidden" green hot0
judge hot2 adapter "hotplug scale 2, adapter appeared while the page is open: buttons shown, message gone" green hot1
judge hot2 noadapter "hotplug scale 2, adapter vanished while the page is open: message back, buttons hidden" green hot2
judge muthot1 adapter "counter-probe: page without the Wi-Fi poll never shows the appeared adapter" red hot1
# Password field width from the settings rect report (`rect name=wpw ... w=`), taken from the hotplug runs:
# the report right after a page switch still carries the previous page's nodes, only the adapter
# appearing on the open page re-reports the final layout. The last wpw line is from before "gone".
FIELD_MIN_W=200
field_w() {
    grep -ao "rect name=wpw x=[0-9]* y=[0-9]* w=[0-9]*" "$OUT/$1/serial.txt" 2>/dev/null | tail -n 1 | sed 's/.*w=//'
}
for n in hot1 hot2; do
    w=$(field_w $n)
    [ -n "$w" ] && [ "$w" -ge "$FIELD_MIN_W" ] && ok "$n: password field fills its row (w=$w)" || bad "$n: password field too narrow (w=${w:-none})"
done
w=$(field_w mutwpw1)
[ -n "$w" ] && [ "$w" -lt "$FIELD_MIN_W" ] && ok "counter-probe: field without fill_row stays narrow (w=$w)" || bad "counter-probe: field without fill_row not caught (w=${w:-none})"

for n in hot1 hot2 muthot1; do
    if ! grep -aq "wlanhot: appear" "$OUT/$n/serial.txt" 2>/dev/null || ! grep -aq "wlanhot: gone" "$OUT/$n/serial.txt" 2>/dev/null; then
        bad "$n: kernel hotplug markers missing"
    fi
done

for n in real1 real2 adapter1 mut1 hot1 hot2 muthot1; do
    c=$(grep -acE 'CRASH|EXCEPTION' "$OUT/$n/serial.txt" 2>/dev/null; true)
    [ "${c:-0}" = 0 ] || bad "$n: crash lines $c"
done
echo "SETTINGSWIFI: $pass passed, $fail failed"
[ "$fail" = 0 ]
