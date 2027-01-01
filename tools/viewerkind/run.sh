#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/viewerkind/run.sh -- one viewer for pictures, PDF, video and music.
#   1. tools/viewerkind/oracle.fi drives the type detection of the viewer on the host.
#   2. The separate viewers must not come back: no program, bundle or association of its own.
#   3. NEGATIVE CONTROL: a detector that ignores the content must turn the oracle red.
# The window itself is measured by tools/bild, tools/pdf, tools/vplay and tools/vplayui.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# run_oracle <source root> -> output in $T/out
run_oracle() {
    mkdir -p "$1/o"
    cp tools/viewerkind/oracle.fi "$1/oracle.fi"
    FIRNLIB="$ROOT/lib" "$FIRNC" "$1/oracle.fi" -o "$1/o/oracle" > "$T/build.log" 2>&1 && "$1/o/oracle" > "$T/out" 2>&1
}

mkdir -p "$T/real/viewer" "$T/mutant/viewer"
cp kernel/user/viewer/vwkind.fi "$T/real/viewer/"
if run_oracle "$T/real" && [ "$(grep -c '^OK' "$T/out")" -ge 17 ] && ! grep -q '^FAIL' "$T/out"; then
    ok "type detection: $(grep -c '^OK' "$T/out") promises"
else
    bad "type detection"; head -20 "$T/build.log"; grep '^FAIL' "$T/out" 2>/dev/null
fi

sed 's/^fn of_bytes(p: u64, n: u64) -> u64 {/&\n    if n != 99999 { return NONE }/' kernel/user/viewer/vwkind.fi > "$T/mutant/viewer/vwkind.fi"
if run_oracle "$T/mutant" && grep -q '^FAIL' "$T/out"; then
    ok "negative control: content ignored turns the oracle red"
else
    bad "negative control did not turn red"
fi

gone=1
for f in kernel/user/pdfview.fi kernel/user/vplay.fi assets/apps/pdfview.osp assets/apps/vplay.osp; do
    [ ! -e "$f" ] || { bad "$f is back"; gone=0; }
done
[ "$gone" = 1 ] && ok "no second viewer program or bundle"
if grep -rnE '/bin/(pdfview|vplay)\b' etc kernel/user tools/usbimg --include='*' 2>/dev/null \
        | grep -vE 'kernel/user/retired\.fi|README\.md' > "$T/old"; then
    bad "an old program name is used outside retired.fi:"; head -5 "$T/old"
else
    ok "old program names only in retired.fi"
fi

echo
echo "VIEWERKIND: $pass passed, $fail failed"
[ "$fail" = 0 ]
