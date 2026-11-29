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
wrap_n=0
wrapper_case() {
    local name=$1 plan=$2 want_exit=$3 want_text=$4 out rc T
    shift 4
    wrap_n=$((wrap_n + 1))
    T=$D/wrap.$wrap_n
    mkdir -p "$T/tools/linuxapps" "$T/tools/lib"
    cp tools/linuxapps/wine-notepad.sh tools/linuxapps/notepad_pix.py tools/linuxapps/guest-wine-notepad.sh "$T/tools/linuxapps/"
    cp tools/linuxapps/notepad-stub-run.sh "$T/tools/linuxapps/run.sh"
    cp tools/lib/tmpdir.sh "$T/tools/lib/"
    out=$(env KERNEL=/dev/null STUB_PLAN="$plan" STUB_STATE="$T/state" "$@" bash "$T/tools/linuxapps/wine-notepad.sh" "$T/wd" "$T/out" 2>&1)
    rc=$?
    if [ "$rc" -eq "$want_exit" ] && grep -q -- "$want_text" <<< "$out"; then
        pass=$((pass + 1)); echo "  OK    $name"
    else
        fail=$((fail + 1)); echo "  FAIL  $name: exit $rc, wanted $want_exit and '$want_text'"; tail -6 <<< "$out"
    fi
}
wrapper_case "green on the first attempt" green 0 "attempts=1 wineserver_assertions=0"
wrapper_case "two wineserver assertions then green" assert,assert,green 0 "attempts=3 wineserver_assertions=2"
wrapper_case "assertion in every attempt is red" assert,assert,assert 1 "attempts=3 wineserver_assertions=3"
wrapper_case "plain red is not retried" red,green 1 "attempts=1 wineserver_assertions=0"
wrapper_case "attempt limit is honoured" assert,assert,green 1 "attempts=2 wineserver_assertions=2" NP_ATTEMPTS=2
wrapper_case "counter-proof red without typing" red 0 "COUNTER: red without typing, as expected" NP_TYPE=0
wrapper_case "counter-proof green is blind" green 1 "checks are blind" NP_TYPE=0
wrapper_case "counter-proof with assertions is inconclusive" assert,assert,assert 1 "inconclusive" NP_TYPE=0
echo "NOTEPAD-SELFTEST: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
