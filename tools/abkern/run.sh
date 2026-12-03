#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/abkern/run.sh -- r104: KERNEL A/B, option 2 (docs/AB-KERNEL.md).
#
# When the trial attempts of a generation are used up, the KERNEL itself puts
# the boot loader back on slot A: it mounts the ESP of its boot disk and
# rewrites `default N` in /osboot.cfg to `default 1` (one byte).
# Measured on a real installed disk (GPT + FAT32 ESP) under QEMU/KVM.
#
#   bash tools/abkern/run.sh [--keep]
#
# SECTIONS
#   1. build + install onto an empty 96 MiB disk
#   2. no trial: the ESP stays untouched (default 2 stays 2)
#   3. trial used up: rollback line AND `default 2` -> 1, rest of the file identical
#   4. counter-proof: confirmed generation -> no flip, config stays at 2
#   5. no default line in the ESP config -> reported, file untouched
#   9. an ESP with only limine.conf: `ota system esp` writes osboot.cfg once (OTA migration)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
KEEP=${1:-}
OUT=${OUT:-$(mktemp -d /tmp/abkern-run.XXXXXX)}
export OUT
[ "$KEEP" = "--keep" ] || trap 'rm -rf "$OUT"' EXIT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
gleich() { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$2', expected '$3'"; fi; }
hat() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hatnicht() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' present but must not be" || ok "$3"; }

ESP="$OUT/ziel.img@@1048576"
esp_conf() { mcopy -i "$ESP" ::/osboot.cfg - 2>/dev/null; }
esp_put()  { mcopy -o -i "$ESP" "$1" ::/osboot.cfg; }

# the ESP config of a run: MODE two = `default 2` and two entries (slot A, slot B),
# MODE none = one entry and no default line. The script rides in the command line of
# every entry (`initsh script=...`), so whichever slot the loader picks runs it.
conf_write() { # file script mode
    local cl="osum vfs nokbd nosched noproc nofs noring3 initsh script=$2"
    {
        echo "timeout 0"
        [ "$3" = two ] && echo "default 2"
        echo
        echo "entry ${BRAND_PRODUCT} A"
        echo "kernel /osum.mb"
        echo "cmdline $cl"
        if [ "$3" = two ]; then
            echo
            echo "entry ${BRAND_PRODUCT} B"
            echo "kernel /osum.mb"
            echo "cmdline $cl"
        fi
    } > "$1"
}

# input of the migration case only: the pre-osboot.cfg menu format
legacy_conf_write() { # file script
    local cl="osum vfs nokbd nosched noproc nofs noring3 initsh script=$2"
    {
        echo "timeout: 0"
        echo "default_entry: 2"
        echo "verbose: yes"
        echo
        for slot in A B; do
            echo "/${BRAND_PRODUCT} $slot"
            echo "    protocol: multiboot1"
            echo "    path: boot():/osum.mb"
            echo "    cmdline: $cl"
            [ "$slot" = A ] && echo
        done
    } > "$1"
}
# boot the installed disk through OVMF + osboot with that ESP config (oneshot.sh must not rewrite it)
lauf() { # name script mode
    conf_write "$OUT/$1.conf" "$2" "$3"
    esp_put "$OUT/$1.conf" || { echo "mcopy failed" >&2; return 1; }
    esp_conf > "$OUT/$1.before"
    ESP_KEEP=1 OUT="$OUT" bash tools/install/oneshot.sh "$1" platte "$2" 600 > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/$1.txt" 2>/dev/null
    esp_conf > "$OUT/$1.after"
    cat "$OUT/$1.rc" 2>/dev/null
}

echo "== 1. build + install =="
printf 'gen=00000001 vor=00000000 v=02 ok=0\n' > "$OUT/erp"
[ "$(stat -c%s "$OUT/erp")" = 36 ] && ok "trial seed is 36 octets" || bad "seed size"
bash tools/install/pakete.sh "$OUT" > "$OUT/pak.log" 2>&1 && ok "base packages built (/quelle1: generation 0 needs /system/AKTUELL)" || bad "pakete.sh"
EXTRA="/erpseed=$OUT/erp" bash tools/install/build.sh "$OUT" > "$OUT/build.log" 2>&1 \
    && ok "image built" || { tail -20 "$OUT/build.log"; bad "build.sh"; }
rm -f "$OUT/ziel.img"
head -c $((96 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
OUT="$OUT" bash tools/install/oneshot.sh inst iso "install /dev/hda --yes;exit" 900 > /dev/null 2>&1
gleich "install onto empty disk" "$(cat "$OUT/inst.rc" 2>/dev/null)" "21"

echo
echo "== 2. no trial: the ESP stays untouched =="
rc=$(lauf n1 "opk install /quelle1/hallo-1.opk;cp /erpseed /system/TRIAL;exit" two)
gleich "boot 1 (arms the trial file)" "$rc" "21"
hat "$OUT/n1.txt" "ab: no trial" "no trial file yet -> kernel does nothing"
hatnicht "$OUT/n1.txt" "ab: esp:" "no ESP access without a failed trial"
grep -qa '^default 2' "$OUT/n1.after" && ok "default is still 2" || bad "ESP changed without a trial"

echo
echo "== 3. trial used up: kernel flips the loader back to slot A =="
rc=$(lauf f1 "exit" two)
gleich "boot 2 (3rd attempt)" "$rc" "21"
hat "$OUT/f1.txt" "ab: TRIAL failed, back to 0" "generation rolled back"
hat "$OUT/f1.txt" "ab: esp: default set to 1" "kernel reports the flip"
grep -qa '^default 1' "$OUT/f1.after" && ok "ESP now reads default 1" || bad "ESP not flipped"
cmp -s <(sed 's/^default 2/default 1/' "$OUT/f1.before") "$OUT/f1.after" \
    && ok "only that one byte changed, the rest of the config is identical" || bad "config differs elsewhere"
mdir -i "$ESP" :: > /dev/null 2>&1 && ok "ESP FAT is still readable after the write" || bad "ESP FAT damaged"

echo
echo "== 4. counter-proof: confirmed generation -> no flip =="
rc=$(lauf c1 "exit" two)
gleich "boot 3" "$rc" "21"
hat "$OUT/c1.txt" "ab: gen=0 confirmed" "nothing in trial any more"
hatnicht "$OUT/c1.txt" "ab: esp:" "no ESP access"
grep -qa '^default 2' "$OUT/c1.after" && ok "ESP stays at default 2" || bad "flipped without a failed trial"

echo
echo "== 5. ESP config without default_entry =="
rc=$(lauf z1 "cp /erpseed /system/TRIAL;exit" none)
rc=$(lauf z2 "exit" none)
hat "$OUT/z2.txt" "ab: TRIAL failed, back to 0" "rollback happens again"
hat "$OUT/z2.txt" "ab: esp: no default line" "kernel says there is no default_entry line"
cmp -s "$OUT/z2.before" "$OUT/z2.after" && ok "config untouched" || bad "config was modified"

echo
echo "== 6. old spelling: /system/ERPROBUNG is still read when /system/TRIAL is absent =="
rc=$(lauf o1 "rm /system/TRIAL;cp /erpseed /system/ERPROBUNG;exit" two)
gleich "boot 1 (seeds the old trial file)" "$rc" "21"
rc=$(lauf o2 "exit" two)
gleich "boot 2" "$rc" "21"
hat "$OUT/o2.txt" "ab: TRIAL failed, back to 0" "the kernel reads the old trial file and rolls back"
grep -qa '^default 1' "$OUT/o2.after" && ok "ESP flipped from the old trial file" || bad "ESP not flipped"

echo
echo "== 7. old spelling: /system/AKTUELL is still read and written when /system/CURRENT is absent =="
rc=$(lauf a1 "cp /system/CURRENT /system/AKTUELL;rm /system/CURRENT;rm /system/ERPROBUNG;cp /erpseed /system/TRIAL;exit" two)
gleich "boot 1 (moves the current file to the old name)" "$rc" "21"
rc=$(lauf a2 "exit" two)
gleich "boot 2" "$rc" "21"
hat "$OUT/a2.txt" "ab: TRIAL failed, back to 0" "rollback writes through the old current file"
hatnicht "$OUT/a2.txt" "ab: TRIAL not writable" "the old current file was found"
grep -qa '^default 1' "$OUT/a2.after" && ok "ESP flipped with only /system/AKTUELL present" || bad "ESP not flipped"

echo
echo "== 8. counter-proof: neither /system/CURRENT nor /system/AKTUELL -> rollback cannot write =="
rc=$(lauf g1 "rm /system/AKTUELL;cp /erpseed /system/TRIAL;exit" two)
rc=$(lauf g2 "exit" two)
hat "$OUT/g2.txt" "ab: TRIAL not writable" "without any current file the rollback is refused"

echo
echo "== 9. migration: an ESP that only has limine.conf gets its osboot.cfg =="
legacy_conf_write "$OUT/m1.conf" "ota system esp;exit"
printf 'menu hidden\nkeywait 300\nlimine first\n' > "$OUT/m1.hdr"
mcopy -o -i "$ESP" "$OUT/m1.conf" ::/limine.conf && mcopy -o -i "$ESP" "$OUT/m1.hdr" ::/osboot.cfg
ESP_KEEP=1 OUT="$OUT" bash tools/install/oneshot.sh m1 platte "ota system esp;exit" 600 > /dev/null 2>&1
sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/m1.txt" 2>/dev/null
esp_conf > "$OUT/m1.after"
hat "$OUT/m1.txt" "ota: boot menu moved from limine.conf to osboot.cfg" "the guest converted the menu"
python3 tools/bootconf/migrate_reference.py "$OUT/m1.conf" "$OUT/m1.hdr" "$OUT/m1.ref" > /dev/null
cmp -s "$OUT/m1.ref" "$OUT/m1.after" && ok "osboot.cfg equals the reference conversion" || bad "osboot.cfg differs from the reference"
grep -qa '^limine first' "$OUT/m1.after" && bad "limine first survived" || ok "limine first is gone"
cp "$OUT/m1.after" "$OUT/m1.first"
ESP_KEEP=1 OUT="$OUT" bash tools/install/oneshot.sh m2 platte "ota system esp;exit" 600 > /dev/null 2>&1
sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/m2.txt" 2>/dev/null
hatnicht "$OUT/m2.txt" "boot menu moved" "a converted config is not converted again"
esp_conf | cmp -s - "$OUT/m1.first" && ok "second run leaves osboot.cfg untouched" || bad "second run changed osboot.cfg"

echo "abkern: $pass/$fail OK/FAIL"
[ "$fail" = 0 ]
