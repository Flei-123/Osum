#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }
PATH_LIMIT=60

mkdir -p "$T/img"
python3 -I tools/appreg/build.py "$ROOT" "$T/img/appreg" > "$T/reg.log" 2>&1 && ok "registry builds" || { cat "$T/reg.log"; bad "registry build"; }
python3 -I tools/brand/editionprofile.py . "$T/img/editions" > "$T/ed.log" 2>&1 && ok "edition profiles build" || { cat "$T/ed.log"; bad "edition profiles"; }

stage() { bash tools/ota/stage-extras.sh "$1" "$2" > "$2.log" 2>&1; }

stage "$T/img" "$T/x1" && ok "stage-extras succeeds" || { cat "$T/x1.log"; bad "stage-extras"; }
cmp -s assets/osum-icons.ttf "$T/x1/lib/icons.ttf" && ok "icon font staged as /lib/icons.ttf" || bad "icon font missing or different"

# An installed device only gets what the feed carries, so a background of the image alone would never reach it.
missing=0
for picture in assets/wallpaper-sea.jpg assets/wallpapers/*.wall assets/wallpapers/*.jpg; do
    name=$(basename "$picture"); [ "$picture" = assets/wallpaper-sea.jpg ] && name=sea.jpg
    cmp -s "$picture" "$T/x1/etc/wallpapers/$name" || { echo "        not in the feed: $picture"; missing=$((missing+1)); }
done
[ "$missing" = 0 ] && ok "every background of the image reaches updated devices" || bad "$missing backgrounds never reach an updated device"

apps=0; wrong=0
for dir in "$T/img/appreg/usr/share/appreg"/*/; do
    id=$(basename "$dir")
    apps=$((apps+1))
    cmp -s "$dir/symbol" "$T/x1/usr/share/appreg/$id/symbol" || wrong=$((wrong+1))
done
[ "$apps" -ge 10 ] && [ "$wrong" = 0 ] && ok "registry staged for $apps apps, symbols identical" || bad "registry staging: $apps apps, $wrong differ"
diff -r "$T/img/editions" "$T/x1/etc/editions" > /dev/null && ok "edition profiles staged (product name)" || bad "edition profiles missing or different"

long=$(cd "$T/x1" && find . -type f | sed 's#^\.##' | awk -v m=$PATH_LIMIT 'length($0) > m' | wc -l)
[ "$long" = 0 ] && ok "all staged paths fit $PATH_LIMIT characters" || bad "$long staged paths too long"
bad_chars=$(cd "$T/x1" && find . -type f | sed 's#^\.##' | grep -vcE '^/(apps|etc|usr/share|lib)/[A-Za-z0-9._/-]+$')
[ "$bad_chars" = 0 ] && ok "all staged paths pass the publisher path rule" || bad "$bad_chars staged paths rejected by the publisher"

: > "$T/empty.txt"
OVERLAY_ASSETS="$T/empty.txt" stage "$T/img" "$T/x2"
[ -e "$T/x2/lib/icons.ttf" ] && bad "counter-proof: empty asset list still stages the font" || ok "counter-proof: empty asset list stages no font"

mkdir -p "$T/noreg"
cp -a "$T/img/editions" "$T/noreg/"
stage "$T/noreg" "$T/x3" && bad "counter-proof: missing registry not detected" || ok "counter-proof: missing registry fails the staging"

# Pinned firmware (BT + WLAN) rides in the dev feed. Skipped when the server has no cache (the stick builder skips the same way).
FW_PATH_LIMIT=60
if [ -r /root/fw-cache/bt/ibt-12-16.sfi ] && [ -r /root/fw-cache/iwlwifi-8265-36.ucode ]; then
    bash tools/ota/stage-firmware.sh "$T/fw1" > "$T/fw1.log" 2>&1 && ok "stage-firmware succeeds" || { cat "$T/fw1.log"; bad "stage-firmware"; }
    for f in lib/firmware/intel/ibt-12-16.sfi lib/firmware/intel/ibt-19-0-4.sfi lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode lib/firmware/i915/tgl_dmc_ver2_12.bin lib/firmware/i915/LICENSE.i915; do
        [ -s "$T/fw1/$f" ] && ok "firmware staged: /$f" || bad "firmware missing: /$f"
    done
    longfw=$(cd "$T/fw1" && find . -type f | sed 's#^\.##' | awk -v m=$FW_PATH_LIMIT 'length($0) > m' | wc -l)
    [ "$longfw" = 0 ] && ok "firmware paths fit $FW_PATH_LIMIT characters" || bad "$longfw firmware paths too long"
    mkdir -p "$T/badcache"
    cp /root/fw-cache/bt/ibt-12-16.sfi "$T/badcache/"
    printf 'x' >> "$T/badcache/ibt-12-16.sfi"
    BT_FW_DIR="$T/badcache" WLAN_FW_FILE=/nonexistent DMC_FW_FILE=/nonexistent bash tools/ota/stage-firmware.sh "$T/fw2" > "$T/fw2.log" 2>&1
    [ ! -e "$T/fw2/lib/firmware/intel/ibt-12-16.sfi" ] && ok "counter-proof: a file that breaks its pin is not staged" || bad "counter-proof: pin-breaking firmware staged"
    [ ! -e "$T/fw2/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode" ] && ok "counter-proof: missing WLAN blob is not staged" || bad "counter-proof: missing WLAN blob staged"
    [ ! -e "$T/fw2/lib/firmware/i915/tgl_dmc_ver2_12.bin" ] && ok "counter-proof: missing DMC blob is not staged" || bad "counter-proof: missing DMC blob staged"
else
    echo "  SKIP  firmware cache missing (/root/fw-cache), firmware staging not checked"
fi

echo "otaextras: $pass ok, $fail fail"
[ "$fail" = 0 ]
