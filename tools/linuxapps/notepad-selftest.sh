#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0
fail=0
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
python3 -I - "$D" <<'PY'
import sys
import numpy

out = sys.argv[1]
width, height = 640, 480


def write(name, image):
    with open("%s/%s.ppm" % (out, name), "wb") as handle:
        handle.write(b"P6\n%d %d\n255\n" % (width, height))
        handle.write(image.tobytes())


screen = numpy.full((height, width, 3), 40, dtype=numpy.uint8)
window = screen.copy()
window[100:300, 100:300] = 255
typed = window.copy()
typed[120:124, 110:210] = 0
dirty = screen.copy()
dirty[0:60, 0:60] = 255
write("baseline", screen)
write("dirty", dirty)
write("window", window)
write("typed", typed)
PY
expect() {
    local name=$1 want=$2 got
    got=$(python3 -I tools/linuxapps/notepad_pix.py "$D/$3.ppm" "$D/$4.ppm" "$D/$5.ppm" 2>&1)
    if [ "${got%% *}" = "$want" ]; then pass=$((pass + 1)); echo "  OK    $name"; else fail=$((fail + 1)); echo "  FAIL  $name: $got"; fi
}
expect "window and typed text" green baseline window typed
expect "no window" red baseline baseline baseline
expect "no typed text" red baseline window window
expect "dirty baseline" red dirty window typed
expect "text without window" red baseline baseline typed
echo "NOTEPAD-SELFTEST: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
