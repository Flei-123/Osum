#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/snap/run.sh -- EDGE SNAP OF FLOATING WINDOWS (kernel/ui/wm/tiling.fi snap_ok / snap_zone / float_drop / float_unmax).
#
# WHAT IT MEASURES (QEMU, window server up, word `hwheeltest`, lines `sn:` from kernel/ui/wm/wmsnapdemo.fi):
#   Two window kinds are dragged through the pointer entry that mouse, touchpad tap-and-hold and touch screen all use
#   (`wminput.on_mouse_btn`): `server` (server-decorated, grabbed on the title bar) and `csd` (frameless client-decorated
#   like Firefox/wayd: grabbed in the client area, the client then asks for the move with `wmgrab.request`).
#   Per kind and zone (left, right, top, top-left, bottom-right):
#     1. hover:  the drop zone code is the right one (1, 2, 3 = top/maximise, 9, 12) and the preview outline is on;
#     2. drop:   the window is snapped (max=1) to exactly the previewed rectangle (top = the whole work area);
#     3. back:   a drag out of the snapped window restores the free size (max=0, same w/h as before the snap).
# COUNTER-PROOFS (an oracle that cannot fail measures nothing):
#   a. word `nosnap`: no zone, no preview, no snap, for both kinds;
#   b. tiling.fi of OLD_BASE (before client-decorated windows were allowed to snap): the `csd` rows must fail while the
#      `server` rows still pass.
#
# Usage: [SNAP_KERNEL=<kernel.mb>] bash tools/snap/run.sh   (builds its own kernels when unset)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh >/dev/null 2>&1
OLD_BASE=a7af2315b   # last main commit whose snap_ok() required a server frame
T=$(mktemp -d)
trap 'git worktree remove --force "$T/old" >/dev/null 2>&1; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

build() { # <tree> <out>
    (cd "$1" && bash tools/build-kernel.sh "$2" >"$T/build.log" 2>&1) || { echo "build failed"; tail -20 "$T/build.log"; exit 1; }
}
run_case() { # <tag> <kernel> [extra words]
    timeout 150 $QEMU_X86 -kernel "$2" -m 256 -append "gfx disp wm wmhold osum vfs hwheeltest nokbd fbres=1280x800 ${3:-}" \
        -serial "file:$T/$1.txt" -display none -no-reboot -vga std \
        -drive "file=$T/d.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
}

# check <serial> <kind>: prints OK/FAIL lines for the five zones of one window kind.
check() {
python3 -I - "$1" "$2" <<'PY'
import re, sys
text = open(sys.argv[1], "rb").read().decode("latin1")
kind = sys.argv[2]
SCREEN_W = 1280
code = {"left": 1, "right": 2, "top": 3, "tl": 9, "br": 12}
rows = {}
for m in re.finditer(r"^sn: (\w+) (\w+) (\w+)((?: \w+=\d+)*)\r?$", text, re.M):
    if m.group(1) != kind:
        continue
    rows[(m.group(2), m.group(3))] = {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", m.group(4))}
def say(ok, msg):
    print(("OK    " if ok else "FAIL  ") + "%s: %s" % (kind, msg))
for zone, want in code.items():
    free, hover, drop, back = (rows.get((zone, p)) for p in ("free", "hover", "drop", "back"))
    if not (free and hover and drop and back):
        say(False, "%s: incomplete `sn:` rows" % zone)
        continue
    say(hover["drope"] == want and hover["pv"] == 1, "%s hover zone %d, preview on (drope=%d pv=%d)" % (zone, want, hover["drope"], hover["pv"]))
    snapped = drop["max"] == 1 and (drop["w"], drop["h"]) == (hover["w"], hover["h"])
    say(snapped, "%s drop snaps to the preview %dx%d (max=%d got %dx%d at %d,%d)" % (zone, hover["w"], hover["h"], drop["max"], drop["w"], drop["h"], drop["x"], drop["y"]))
    edge = {"left": lambda d: d["x"] == 0, "right": lambda d: d["x"] + d["w"] == SCREEN_W,
            "top": lambda d: d["x"] == 0 and d["y"] == 0 and d["w"] == SCREEN_W,
            "tl": lambda d: d["x"] == 0 and d["y"] == 0, "br": lambda d: d["x"] + d["w"] == SCREEN_W}[zone](drop)
    say(edge, "%s drop sits on its screen edge" % zone)
    say(back["max"] == 0 and (back["w"], back["h"]) == (free["w"], free["h"]),
        "%s drag out restores the free size %dx%d (max=%d got %dx%d)" % (zone, free["w"], free["h"], back["max"], back["w"], back["h"]))
PY
}

report() { # <serial> <kind> <label>
    local l
    while IFS= read -r l; do
        case "$l" in "OK "*) ok "$3 ${l#OK    }" ;; "FAIL "*) bad "$3 ${l#FAIL  }" ;; esac
    done < <(check "$1" "$2")
}

count() { # <serial> <kind> <pattern>: number of `sn:` rows of the kind matching the pattern
    grep -ac "^sn: $2 .*$3" "$1"
}

K=${SNAP_KERNEL:-$T/new.mb}
[ -z "${SNAP_KERNEL:-}" ] && build . "$K"
git worktree add --detach "$T/old" HEAD >/dev/null 2>&1 || { echo "worktree failed"; exit 1; }
git show "$OLD_BASE:kernel/ui/wm/tiling.fi" > "$T/old/kernel/ui/wm/tiling.fi" || { echo "no $OLD_BASE"; exit 1; }
build "$T/old" "$T/old.mb"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 32768 --v3 /lib/ \
    /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf >/dev/null 2>&1

echo "== snap on: both window kinds, five zones each"
run_case on "$K"
[ "$(grep -ac '^sn: ' "$T/on.txt")" -ge 40 ] && ok "at least 40 sn rows printed" || bad "fewer than 40 sn rows"
report "$T/on.txt" server "server window"
report "$T/on.txt" csd "client-decorated window"

echo "== counter-proof a: word nosnap"
run_case nosnap "$K" nosnap
n=$(count "$T/nosnap.txt" server 'hover drope=0 pv=0')
c=$(count "$T/nosnap.txt" csd 'hover drope=0 pv=0')
[ "$n" = 5 ] && [ "$c" = 5 ] && ok "nosnap: no zone and no preview for both kinds (5 + 5 rows)" || bad "nosnap still snaps (server $n, csd $c of 5)"
m=$(grep -ac '^sn: .* drop max=1' "$T/nosnap.txt")
[ "$m" = 0 ] && ok "nosnap: no window ends snapped" || bad "nosnap: $m windows snapped"

echo "== counter-proof b: tiling.fi from $OLD_BASE"
run_case old "$T/old.mb"
s=$(check "$T/old.txt" server | grep -c '^OK')
sf=$(check "$T/old.txt" server | grep -c '^FAIL')
cf=$(check "$T/old.txt" csd | grep -c '^FAIL')
[ "$sf" = 0 ] && ok "old code: server windows still snap ($s checks)" || bad "old code: server rows fail ($sf)"
[ "$cf" -ge 5 ] && ok "old code: client-decorated windows do NOT snap ($cf failed checks)" || bad "counter-proof: old code still snaps csd windows ($cf failures)"

echo "snap: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
