#!/usr/bin/env bash
set -uo pipefail
OUT=${3:?run directory}
attempt=$(($(cat "$STUB_STATE" 2> /dev/null || echo 0) + 1))
echo "$attempt" > "$STUB_STATE"
outcome=$(echo "$STUB_PLAN" | cut -d, -f"$attempt")
printf 'wayd: ready on /tmp/wayland-0\nwayd: window c=2\n' > "$OUT/ser.txt"
case "$outcome" in
    assert) printf 'WINE-NP FATAL wineserver assertion, servers=1\n' > "$OUT/ser.clean" ;;
    green) printf 'WINE-NP exit rc=0\nWINE-NP saved: hello world!\n' > "$OUT/ser.clean" ;;
    red) printf 'WINE-NP exit rc=0\nWINE-NP saved: \n' > "$OUT/ser.clean" ;;
    *) exit 1 ;;
esac
python3 -I - "$OUT" "$outcome" << 'PY'
import sys
import numpy

out, outcome = sys.argv[1:3]
width, height = 640, 480


def write(name, image):
    with open("%s/%s.ppm" % (out, name), "wb") as handle:
        handle.write(b"P6\n%d %d\n255\n" % (width, height))
        handle.write(image.tobytes())


screen = numpy.full((height, width, 3), 40, dtype=numpy.uint8)
window = screen.copy()
window[100:300, 100:300] = 255
typed = window.copy()
if outcome != "red":
    typed[120:124, 110:210] = 0
write("baseline", screen)
write("window", window)
write("typed", typed)
PY
