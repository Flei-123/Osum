#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/picload/run.sh -- the shared picture loader (kernel/user/picture/) on the host: phone photos up to 50 MP,
# a large PNG, EXIF turn, broken and oversized files, each against Pillow and a memory ceiling.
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

python3 -c 'import PIL' 2>/dev/null && [ -x /usr/bin/time ] \
    || { echo "PICLOAD: skipped, needs Pillow and /usr/bin/time"; exit 0; }

# build_oracle <name> [picture dir]: the oracle imports the user modules, so they sit next to it.
build_oracle() {
    mkdir "$T/src-$1"
    ln -s "$ROOT"/kernel/user/* "$T/src-$1/"
    if [ -n "${2:-}" ]; then rm "$T/src-$1/picture"; ln -s "$2" "$T/src-$1/picture"; fi
    cp tools/picload/oracle.fi "$T/src-$1/picload_oracle.fi"
    "$FIRNC" --profile=app $FIRN_UNMARKED_FLAG "$T/src-$1/picload_oracle.fi" -o "$T/$1" > "$T/$1.log" 2>&1 \
        || { head -20 "$T/$1.log"; return 1; }
}

python3 -I tools/picload/mkpictures.py "$T/img" || { echo "PICLOAD: no test pictures"; exit 1; }
build_oracle real || { echo "PICLOAD: the oracle does not build"; exit 1; }
if python3 -I tools/picload/check.py "$T/real" "$T/img"; then ok "all pictures"; else bad "pictures"; fi

# Negative control: the EXIF turn taken the wrong way round must be noticed.
cp -r kernel/user/picture "$T/mutant"
sed -i 's|orientation == 6 {|orientation == 8 {|' "$T/mutant/picshrink.fi"
cmp -s "$T/mutant/picshrink.fi" kernel/user/picture/picshrink.fi && bad "mutant is identical to the original"
build_oracle mut "$T/mutant" || bad "the mutant does not build"
python3 -I tools/picload/check.py "$T/mut" "$T/img" > "$T/mut.out" 2>&1 \
    && bad "a wrong EXIF turn passes" || ok "a wrong EXIF turn is refused"

# One way from file to pixels: no picture consumer may call a file decoder itself again.
if grep -nE 'image\.(png|bmp)_read|gif\.gif_read' kernel/user/viewer kernel/user/explorer kernel/user/expdlg.fi \
    kernel/user/uikit kernel/user/cliphist -r; then
    bad "a second decode path next to picture/picload.fi"
else
    ok "one decode path"
fi

echo "PICLOAD: $pass passed, $fail failed"
[ "$fail" = 0 ]
