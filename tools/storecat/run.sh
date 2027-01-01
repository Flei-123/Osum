#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
FEED=${STORECAT_FEED:-/srv/store/osum/aktuell}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }
CHECK="python3 -I tools/storecat/check.py"

out=$($CHECK "$ROOT" tools/loader/apps.tab) && ok "apps.tab: no duplicate, base-twin or dev package" || { bad "apps.tab has bad packages"; echo "$out"; }

cp tools/loader/apps.tab "$T/dup.tab"
echo 'trash|trashbin|1.0.0|Recycle Bin|Restore deleted files|trash|fenster' >> "$T/dup.tab"
$CHECK "$ROOT" "$T/dup.tab" > "$T/dup.txt" && bad "mutant: trash next to trashbin not caught" || { grep -q 'trash runs /bin/trashbin' "$T/dup.txt" && ok "mutant: trash next to trashbin is caught" || bad "mutant: wrong message"; }

cp tools/loader/apps.tab "$T/dev.tab"
echo 'widgetdemo|widgetdemo|1.0.0|Widgets|Demo|demo|fenster' >> "$T/dev.tab"
$CHECK "$ROOT" "$T/dev.tab" > "$T/dev.txt" && bad "mutant: widgetdemo package not caught" || { grep -q 'dev profile' "$T/dev.txt" && ok "mutant: widgetdemo package is caught" || bad "mutant: wrong message"; }

if [ -f "$FEED/INDEX" ]; then
    out=$($CHECK "$ROOT" tools/loader/apps.tab "$FEED") && ok "live feed matches apps.tab, no duplicate catalog names" || { bad "live feed is stale or duplicated"; echo "$out"; }
    mkdir -p "$T/feed"; cp "$FEED/INDEX" "$T/feed/INDEX"; [ -f "$FEED/apps.tsv" ] && cp "$FEED/apps.tsv" "$T/feed/apps.tsv"
    printf 'A\tcom.fleitec.zip\tArchive\tArchive\ttools\n' >> "$T/feed/apps.tsv"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed" > "$T/cons.txt" && bad "mutant: console tool in catalog not caught" || { grep -q 'console tool zip' "$T/cons.txt" && ok "mutant: console tool in catalog is caught" || bad "mutant: wrong message"; }
    printf 'A\tcom.fleitec.nedit\tEditor\tEditor\tproductivity\n' >> "$T/feed/apps.tsv"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed" > "$T/hid.txt" && bad "mutant: internal app in catalog not caught" || { grep -q 'catalog shows nedit' "$T/hid.txt" && ok "mutant: internal app in catalog is caught" || bad "mutant: wrong message"; }
    printf 'trash\t1.0.0\t0\t1\ttrash-1.opk\tx86_64\n' >> "$T/feed/INDEX"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed" > "$T/feed.txt" && bad "mutant: stale trash in INDEX not caught" || { grep -q 'feed package trash' "$T/feed.txt" && ok "mutant: stale trash in INDEX is caught" || bad "mutant: wrong message"; }
    mkdir -p "$T/feed2"; cp "$FEED/INDEX" "$T/feed2/INDEX"; [ -f "$FEED/apps.tsv" ] && cp "$FEED/apps.tsv" "$T/feed2/apps.tsv"
    # A second row with a fixed version would contradict the catalog as soon as the live foot is newer.
    grep -q $'^foot\t' "$T/feed2/INDEX" || printf 'foot\t1.0.0\t0\t1\tfoot-1.opk\tx86_64\n' >> "$T/feed2/INDEX"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed2" > "$T/lx.txt" && ok "linux app package foot in INDEX is accepted" || { bad "linux app package foot rejected"; cat "$T/lx.txt"; }
    printf 'A\tcom.fleitec.linuxrt\tLinux runtime\tLinux runtime\tsystem\n' >> "$T/feed2/apps.tsv"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed2" > "$T/rt.txt" && bad "mutant: linuxrt in catalog not caught" || { grep -q 'catalog shows linuxrt' "$T/rt.txt" && ok "mutant: linuxrt in catalog is caught" || bad "mutant: wrong message"; }
    printf 'A\tcom.fleitec.zip\tZip\tZip\ttools\n' >> "$T/feed2/apps.tsv"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed2" > "$T/zip.txt" && bad "mutant: zip in catalog not caught" || { grep -q 'catalog shows zip' "$T/zip.txt" && ok "mutant: zip in catalog is caught" || bad "mutant: wrong message"; }
    mkdir -p "$T/feed4"; cp "$FEED/INDEX" "$T/feed4/INDEX"; [ -f "$FEED/apps.tsv" ] && cp "$FEED/apps.tsv" "$T/feed4/apps.tsv"
    printf 'dev-all\t1.0.0\t0\t1\tdev-all-1.opk\tx86_64\n' >> "$T/feed4/INDEX"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed4" > "$T/devpkg.txt"
    grep -q 'feed package dev-all' "$T/devpkg.txt" && { bad "developer package dev-all rejected"; cat "$T/devpkg.txt"; } || ok "developer package dev-all in INDEX is accepted"
    mkdir -p "$T/feed3"; cp "$FEED/INDEX" "$T/feed3/INDEX"; cp "$FEED/apps.tsv" "$T/feed3/apps.tsv"
    sed -i 's/^certus\t[^\t]*/certus\t0.0.1/' "$T/feed3/INDEX"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed3" > "$T/ver.txt" && bad "mutant: INDEX older than the catalog version not caught" || { grep -q 'INDEX has certus 0.0.1' "$T/ver.txt" && ok "mutant: INDEX older than the catalog version is caught" || bad "mutant: wrong message"; }
    grep -v $'^certus\t' "$FEED/INDEX" > "$T/feed3/INDEX"
    $CHECK "$ROOT" tools/loader/apps.tab "$T/feed3" > "$T/gone.txt" && bad "mutant: catalog package missing in INDEX not caught" || { grep -q 'INDEX has no package certus' "$T/gone.txt" && ok "mutant: catalog package missing in INDEX is caught" || bad "mutant: wrong message"; }
else
    echo "  SKIP  live feed not present ($FEED)"
fi
echo "STORECAT: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
