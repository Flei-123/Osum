#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/input.sh -- ROUND WAYLAND-INPUT: KEYBOARD, POINTER AND CLIPBOARD OF wayd, with a real libwayland client.
#
#   bash tools/wayland/input.sh [<work dir>]        (start it through /root/jarvis/bin/heavy)
#
# Three programs (tools/wayland/wlin.c, libwayland-client 1.21 + xdg-shell, static musl, started three times: C, A, B) run on wayd in
# the real window server. The host sends REAL input over the QEMU monitor (sendkey, mouse), reads what each program saw from the
# serial line, and checks it:
#
#   2. the keymap: wl_keyboard.keymap = a memfd with the xkb text of the layout; size and CRC are those of the file the host compiled
#      with libxkbcommon (tools/wayland/genkeys.py), repeat_info, seat name, seat version
#   3. focus: only the focused program gets keys (the counter-proof: the others get nothing); a click moves the focus
#      (wl_keyboard.leave / enter with serials)
#   4. keys: the key codes and modifiers wayd sent are fed into libxkbcommon on the host the way a client does -- the keysyms must
#      be  a A 1 exclam Ctrl+c Up
#   5. the pointer: enter / motion / button / frame / leave with window coordinates (24.8), and the position is the one clicked
#   6. the clipboard: client to client (set_selection, offer, receive through a descriptor), into the OrientOS clipboard and out of
#      it; the counter-proofs: no set_selection -> selection=none, a wrong serial is refused, a client that dies empties the selection
#      images too (section 7a): image/png through both bridges, a 300000-octet pattern, its FNV-1a hash compared with the host's
#   7. the locked screen gives and takes nothing
#   7d. the drag icon: the surface given to start_drag is drawn at the pointer (screenshot in the middle of a drag)
#   8. the layout switch (Ctrl+Alt+L): every keyboard gets the keymap of the new layout; the keys of the German layout come out right
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
note(){ printf '        %s\n' "$1"; }

TMPD=${1:-$(mktemp -d)}
[ -n "${1:-}" ] || trap 'rm -rf "$TMPD"' EXIT
mkdir -p "$TMPD/bin"
WLB=${WLBUILD:-/root/wl-build}
PROGS="sh sleep echo cat ls chmod wayd"
[ -n "${DRAGBAR_ONLY:-}" ] && PROGS="$PROGS taskbar"

echo "== 1. build =="
. tools/lib/firnenv.sh
if python3 tools/wayland/gen.py 2>/dev/null | cmp -s - kernel/user/wlproto.fi; then
    ok "wlproto.fi is what gen.py generates"
else
    bad "kernel/user/wlproto.fi differs from tools/wayland/gen.py"
fi
if python3 tools/wayland/genkeys.py 2>/dev/null | cmp -s - kernel/user/wl_keytab.fi; then
    ok "wl_keytab.fi is what genkeys.py generates (from the host's libxkbcommon)"
else
    bad "kernel/user/wl_keytab.fi differs from tools/wayland/genkeys.py"
fi
python3 tools/wayland/genkeys.py --keymaps "$TMPD/km" 2>"$TMPD/km.txt" \
    && ok "keymaps compiled by libxkbcommon and compiled AGAIN from their own text: $(tr '\n' ' ' < "$TMPD/km.txt")" \
    || bad "keymap generation: $(cat "$TMPD/km.txt")"
if bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1; then
    ok "firnc0 builds $(echo $PROGS | wc -w) programs (wayd with wl_input, wl_data, wl_msg)"
else
    bad "the programs do not build"; tail -15 "$TMPD/b.txt" | sed 's/^/        /'
    echo "WL-INPUT: $pass passed, $fail failed"; exit 1
fi
if ./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1; then
    ok "the kernel builds"
else
    bad "the kernel does not build"; tail -5 "$TMPD/k.txt" | sed 's/^/        /'
    echo "WL-INPUT: $pass passed, $fail failed"; exit 1
fi
if bash tools/wayland/build-wlin.sh "$TMPD"; then
    ok "wlin: a Wayland program, libwayland-client + xdg-shell, static musl"
else
    bad "wlin does not build (needs $WLB, docs/RUNDE-WAYLAND.md 9)"
    grep -v 'GNU-stack\|deprecated' "$TMPD/wl.txt" | head -5 | sed 's/^/        /'
    echo "WL-INPUT: $pass passed, $fail failed"; exit 1
fi

if musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$TMPD/idle" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/idle.c 2>"$TMPD/idle.txt"; then
    ok "idle: counts the system calls of the whole system over a pause"
else
    bad "idle does not build"; head -3 "$TMPD/idle.txt" | sed 's/^/        /'
fi

if musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$TMPD/asuid" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/wayland/asuid.c 2>"$TMPD/asuid.txt"; then
    ok "asuid: starts wayd under the session user id (WAYD_UID, default 1000)"
else
    bad "asuid does not build"; head -3 "$TMPD/asuid.txt" | sed 's/^/        /'
fi

# three programs: C first (slot 0), then A (slot 1), B last -- the newest window has the focus, so B starts with it.
cat > "$TMPD/g.sh" <<'EOS'
wayd /tmp/wayland-0 2000000000 &
sleep 2
idle 5000 wayd-alone
wlin /tmp/wayland-0 900 C badserial sub proto frame forms dragdst &
sleep 5
wlin /tmp/wayland-0 900 A copy=hello-from-A seat2 cursor=9 badcursor=29 hidecursor &
sleep 5
wlin /tmp/wayland-0 900 B paste dragsrc dragicon dragtext=hello-from-B &
sleep 5
echo ==W-READY==
sleep 700
echo ==FERTIG==
EOS
# DRAGBAR_ONLY=1 (tools/wayland/dragbar.sh): the task bar, one drag source, and only section input_dragbar.sh
if [ -n "${DRAGBAR_ONLY:-}" ]; then
    cat > "$TMPD/g.sh" <<'EOS'
taskbar &
wayd /tmp/wayland-0 2000000000 &
sleep 2
wlin /tmp/wayland-0 900 B dragsrc dragicon dragtext=hello-from-B &
sleep 5
echo ==W-READY==
sleep 700
EOS
    # the harder case: the server of an installed app lacks window.float, so only WS_TRANSIENT lifts its drag picture
    WAYD_LABEL=${WAYD_LABEL-app:wlgate}
fi
# wayd runs as the session user (uid 1000) like on a real system (xfxd); the clients stay root (a native setter is a root program).
# A root wayd hides permission bugs (files it makes, layers it may set). WAYD_UID=0 runs it as root again.
WAYD_UID=${WAYD_UID-1000}
[ "$WAYD_UID" != 0 ] && [ -n "$WAYD_UID" ] && sed -i "s|^wayd /tmp/wayland-0|chmod 777 /tmp\n${WAYD_LABEL:+export ASUID_LABEL=$WAYD_LABEL\n}asuid $WAYD_UID /bin/wayd /tmp/wayland-0|" "$TMPD/g.sh"
A=(build "$TMPD/disk.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf"
   "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/ /var/ /var/log/ /etc/ /usr/ /usr/share/ /usr/share/wayd/
   "/usr/share/wayd/keymap-us.xkb=$TMPD/km/keymap-us.xkb" "/usr/share/wayd/keymap-de.xkb=$TMPD/km/keymap-de.xkb"
   "/bin/wlin=$TMPD/wlin" "/bin/idle=$TMPD/idle" "/bin/asuid=$TMPD/asuid" "/t/g.sh=$TMPD/g.sh")
if [ -n "${DRAGBAR_ONLY:-}" ]; then
    printf 'on\n' > "$TMPD/uitrace"
    A+=(/etc/ "/etc/uitrace=$TMPD/uitrace")
fi
[ -f assets/osum-icons.ttf ] && A+=("/lib/icons.ttf=assets/osum-icons.ttf")
[ -f assets/osum-sans-bold.ttf ] && A+=("/lib/bold.ttf=assets/osum-sans-bold.ttf")
# BASE_WAYD=<elf> runs the idle measurement against another wayd (the one before this round: a busy loop) -- with IDLE_ONLY=1
for p in $PROGS; do
    if [ "$p" = wayd ] && [ -n "${BASE_WAYD:-}" ]; then A+=("/bin/wayd=$BASE_WAYD"); else A+=("/bin/$p=$TMPD/bin/$p.elf"); fi
done

bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 \
    && ok "the disk: $(stat -c%s "$TMPD/disk.img") octets" \
    || { bad "mkfs"; tail -3 "$TMPD/mkfs.txt" | sed 's/^/        /'; echo "WL-INPUT: $pass passed, $fail failed"; exit 1; }

echo "== 2. boot: window server, wayd, three Linux Wayland programs =="
SOCK="$TMPD/mon.sock"; rm -f "$SOCK"
ACC=(); [ -w /dev/kvm ] && ACC=(-accel kvm -cpu host)
timeout 900 qemu-system-x86_64 "${ACC[@]}" -kernel "$TMPD/k0.img" -m 768 \
    -append "gfx disp wm wmdauer wmshell osum vfs bus keylog script=sh /t/g.sh;exit" \
    -serial "file:$TMPD/ser.txt" -display none -no-reboot -vga std \
    -monitor "unix:$SOCK,server,nowait" \
    -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$TMPD/qemu.txt" 2>&1 &
QPID=$!
waitfor() { # marker seconds
    local i=0
    while [ $i -lt $(( $2 * 5 )) ]; do
        grep -qaF -- "$1" "$TMPD/ser.txt" 2>/dev/null && return 0
        kill -0 "$QPID" 2>/dev/null || return 1
        sleep 0.2; i=$((i + 1))
    done
    return 1
}
clean() { tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" | tr -d '\r'; }
L() { clean | grep -ao "wlin\[$1\]: .*"; }       # all lines of one program
lines() { L "$1" | wc -l; }
# the lines of program $1 after the mark (mark = number of lines at that moment)
since() { L "$1" | tail -n +$(( $2 + 1 )); }
declare -A M
wmforms() { clean | grep -a 'wm: form=' | tail -n +$(( $1 + 1 )); }
lastform() { sed -E 's/.*wm: form=([0-9]+) .*/\1/' <<< "$1" | tail -1; }
mark() { local x; for x in A B C; do M[$x]=$(lines $x); done; }
keys() { # monitor commands, one key each
    : > "$TMPD/k.txt"; local k; for k in "$@"; do echo "sendkey $k" >> "$TMPD/k.txt"; done
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/k.txt" 0.4 > /dev/null 2>&1
    sleep 2
}
klick() { # x y  (screen)
    python3 tools/themestore/click.py "$1,$2" > "$TMPD/c.txt" 2>/dev/null
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/c.txt" > /dev/null 2>&1
    sleep 2
}
# A click that is meant to move the focus: the relative mouse of the monitor can drift under load, so a click that did not land on
# the window (no button press seen by it) is tried again, three times at most.
focusclick() { # program slot
    local n=0 m
    while [ $n -lt 3 ]; do
        m=$(lines "$1")
        klick $(gx "$2" 40) $(gy "$2" 30)
        L "$1" | tail -n +$(( m + 1 )) | grep -qa "button=272 state=1" && return 0
        n=$((n + 1))
    done
    return 1
}
has()    { grep -qaF -- "$2" <<< "$1" && ok "$3" || { bad "$3 -- '$2' missing"; }; }
hasnot() { grep -qaF -- "$2" <<< "$1" && bad "$3 -- '$2' is there and should not be" || ok "$3"; }
num() { sed -E "s/.* $2=([0-9]+).*/\1/" <<< "$1" | head -1; }

if [ -n "${IDLE_ONLY:-}" ]; then
    waitfor "idle[wayd-alone]" 120
    sleep 8
    ID0=$(clean | grep -ao 'idle\[wayd-alone\]: syscalls=[0-9]* in [0-9]* ms ([0-9]* per second)' | tail -1)
    printf 'quit\n' | socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
    wait "$QPID" 2>/dev/null
    echo "IDLE ONLY: $ID0"
    exit 0
fi
# the window geometry as wayd printed it: slot, x, y, inx, iny
geom() { clean | grep -ao "wayd: window c=$1 x=[0-9]* y=[0-9]* inx=[0-9]* iny=[0-9]* w=[0-9]* h=[0-9]*" | tail -1; }
gx() { local g; g=$(geom $1); echo $(( $(num "$g" x) + $(num "$g" inx) + $2 )); }
gy() { local g; g=$(geom $1); echo $(( $(num "$g" y) + $(num "$g" iny) + $2 )); }
if [ -n "${DRAGBAR_ONLY:-}" ]; then
    . tools/wayland/input_dragbar.sh
    exit $?
fi
if waitfor "==W-READY==" 400; then
    ok "the three programs are up"
else
    bad "the script did not get ready"; clean | tail -30 | sed 's/^/        /'
fi
sleep 3
for x in A B C; do
    L $x | grep -qa "window up" && ok "wlin[$x] opened its window on wayd" || bad "wlin[$x] has no window"
done
note "slots: C $(geom 0 | cut -c14-)  A $(geom 1 | cut -c14-)  B $(geom 2 | cut -c14-)"

echo "== 2b. idle: wayd sleeps in poll() =="
ID0=$(clean | grep -ao 'idle\[wayd-alone\]: syscalls=[0-9]* in [0-9]* ms ([0-9]* per second)' | tail -1)
note "$ID0"
n0=$(num "$ID0" syscalls)
[ -n "$n0" ] && [ "$n0" -lt 2000 ] && ok "no client, no window: the whole system made $n0 system calls in 5 s (a busy loop makes tens of thousands)" \
    || bad "idle with wayd alone: '$ID0'"

echo "== 2c. sub-surfaces (wl_subcompositor): C made two children of its window =="
has "$(L C | grep -a 'sub:')" "sub: up" "wlin[C]: wl_subcompositor bound, two get_subsurface + commits + roundtrip -- no protocol error"
hasnot "$(L C)" "protocol error" "wlin[C]: no protocol error from the server"
FORMS=$(L C | grep -a 'forms: form=')
for f in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do
    has "$FORMS" "forms: form=$f r=0 errno=0" "WIG_CURSOR accepts the form $f (COPY 10, MOVE 11 and the glyphs up to NONE 16 included)"
done
has "$FORMS" "forms: form=17 r=-1 errno=22" "WIG_CURSOR refuses the form 17 with EINVAL"
has "$(L C | grep -a 'frame: before-commit')" "before-commit done=0" "wlin[C]: a wl_surface.frame request is NOT answered before the surface commits"
has "$(L C | grep -a 'frame: after-commit')" "after-commit done=1" "wlin[C]: the frame callback arrives after the commit"
FL=$(L C | grep -a 'frame: loop' | head -1)
FC=$(sed -n 's/.*cycles=\([0-9]*\) .*/\1/p' <<< "$FL")
if [ -n "$FC" ] && [ "$FC" -ge 5 ] && [ "$FC" -le 400 ]; then
    ok "wlin[C]: frame+commit cycles are paced by the server (cycles=$FC in 2 s, not a busy loop)"
else
    bad "wlin[C]: frame loop cycles='$FC' ('$FL')"
fi
has "$(L C | grep -a 'proto:')" "proto: viewport ok deco-mode=1" "wlin[C]: wp_viewporter (get_viewport, set_source/destination) accepted; xdg-decoration grants the client_side mode (1) the client asked for"
has "$(L C | grep -a 'kdedeco:')" "kdedeco: modes=2 last=1 err=0" "wlin[C]: org_kde_kwin_server_decoration answers the requested client mode once and stays silent on repeats (no request/mode loop)"
printf 'screendump %s\n' "$TMPD/sub.ppm" | timeout 20 socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
sleep 3
CX=$(gx 0 0); CY=$(gy 0 0)
subpx=$(python3 - "$TMPD/sub.ppm" "$CX" "$CY" <<'PYEOF'
import sys
f = open(sys.argv[1], 'rb').read()
cx, cy = int(sys.argv[2]), int(sys.argv[3])
# P6 header: magic, width, height, maxval
parts = f.split(None, 4)
w, h = int(parts[1]), int(parts[2])
data = parts[4] if len(parts) > 4 else b''
off = len(f) - w * h * 3
def px(x, y):
    i = off + (y * w + x) * 3
    return tuple(f[i:i + 3])
print("magenta", px(cx + 150 + 8, cy + 70 + 8))
print("green", px(cx + 4, cy + 4))
print("parent", px(cx + 100, cy + 100))
print("outside", px(cx + 150 + 20, cy + 70 + 8))
PYEOF
)
note "$(tr '\n' ' ' <<< "$subpx")"
has "$subpx" "magenta (255, 0, 255)" "the child at (150,70) is on screen inside the parent window (255,0,255)"
has "$subpx" "green (0, 255, 0)" "the child at (-8,-8) is clipped but its inner part (8x8) shows at the window corner"
has "$subpx" "parent (242, 242, 242)" "the parent's own pixels are still there where no child is"
has "$subpx" "outside (242, 242, 242)" "COUNTER-PROOF: right of the 16x16 child the parent shows again (no smear)"

echo "== 3. the keymap =="
FSIZE_US=$(( $(stat -c%s "$TMPD/km/keymap-us.xkb") + 1 ))
CRC_US=$(python3 -c "import zlib,sys;print('0x%08x'%zlib.crc32(open('$TMPD/km/keymap-us.xkb','rb').read()))")
for x in A B C; do
    km=$(L $x | grep -a "keymap fmt" | head -1)
    has "$km" "fmt=1 size=$FSIZE_US crc=$CRC_US head=xkb_keymap" "wlin[$x]: the keymap is the file the host compiled (size $FSIZE_US, crc $CRC_US)"
done
rp=$(L A | grep -a "repeat rate" | head -1)
has "$rp" "rate=25 delay=400" "wl_keyboard.repeat_info (seat version 5)"
has "$(L A | grep -a 'seat caps')" "caps=7 version=5" "seat: pointer + keyboard + touch, version 5"
has "$(L A | grep -a 'seat name')" "name=seat0" "wl_seat.name"

echo "== 4. focus: the newest window (B) has the keyboard, the others get nothing =="
has "$(L B)" "kb enter" "B got wl_keyboard.enter at once (it holds the focus)"
has "$(L B | grep -a 'selection')" "selection=none" "B: nothing was copied yet -> selection=none (no set_selection, no offer)"
mark
keys a
sleep 1
has "$(since B ${M[B]})" "key=30 state=1" "B: the key 'a' arrived as evdev 30 (pressed)"
has "$(since B ${M[B]})" "key=30 state=0" "B: ... and released"
hasnot "$(since A ${M[A]})" "key=" "COUNTER-PROOF: A (no focus) got no key"
hasnot "$(since C ${M[C]})" "key=" "COUNTER-PROOF: C (no focus) got no key"

echo "== 5. a click moves the focus and the pointer =="
mark
AX=$(gx 1 40); AY=$(gy 1 30)
WMF=$(clean | grep -ac 'wm: form=')
klick $AX $AY
sa=$(since A ${M[A]}); sb=$(since B ${M[B]})
has "$sa" "kb enter" "A got wl_keyboard.enter after the click"
has "$sb" "kb leave" "B got wl_keyboard.leave"
has "$sa" "ptr enter" "A: wl_pointer.enter"
has "$sa" "cursor: set_shape serial=" "A: wp_cursor_shape_device_v1.set_shape(enter serial, text) sent"
has "$sa" "cursor: set_shape with a wrong serial" "A: set_shape with a wrong serial sent at the button press"
fm=$(wmforms $WMF)
has "$fm" "wm: form=1 " "window server: the cursor became the text form (shape text -> F_TEXT)"
[ "$(lastform "$fm")" = 1 ] && ok "COUNTER-PROOF: the set_shape with a wrong serial changed nothing (last form stays 1)" \
    || bad "last window server form is '$(lastform "$fm")', expected 1 (text)"
# the pointer travelled over the screen to get here: enter came where it first touched the window, the position that counts is the
# last motion before the button
pe=$(grep -a "ptr motion" <<< "$sa" | tail -1)
ex=$(num "$pe" x); ey=$(num "$pe" y)
if [ "${ex:-x}" -ge 36 ] && [ "${ex:-x}" -le 44 ] && [ "${ey:-x}" -ge 26 ] && [ "${ey:-x}" -le 34 ]; then
    ok "the pointer stood at window coordinates ($ex,$ey) when it was clicked at (40,30), +-4"
else
    bad "pointer at ($ex,$ey), expected about (40,30)"
fi
has "$sa" "ptr button serial=" "A: wl_pointer.button"
has "$sa" "button=272 state=1" "... BTN_LEFT pressed"
has "$sa" "button=272 state=0" "... and released"
has "$sa" "ptr frame" "wl_pointer.frame closes the group"
has "$sa" "kb2 enter" "SECOND seat binding of A: wl_keyboard.enter too (Firefox binds wl_seat twice)"
has "$sa" "ptr2 enter" "... and wl_pointer.enter"
has "$sa" "ptr2 button button=272 state=1" "... and the button press"
has "$sa" "ptr2 frame" "... and wl_pointer.frame"
hasnot "$sb" "ptr button" "COUNTER-PROOF: B (the click was not on it) got no button, though the pointer passed over it on its way"
# set_cursor without a surface hides the pointer over A's window
WMH=$(clean | grep -ac 'wm: form=')
mark
keys z
sleep 1
has "$(since A ${M[A]})" "cursor: set_cursor serial=" "A: wl_pointer.set_cursor(enter serial, no surface) sent (key z)"
has "$(wmforms $WMH)" "wm: form=16 " "window server: set_cursor without a surface hid the pointer (F_NONE)"
# a key now goes to A
mark
keys b
has "$(since A ${M[A]})" "key=48 state=1" "the key 'b' (evdev 48) goes to A now"
has "$(since A ${M[A]} | grep -a 'kb2 key')" "key=48 state=1" "... and to the second keyboard object of A"
mark
keys x
has "$(since A ${M[A]})" "seat2 released" "A releases its second keyboard + pointer (key x)"
mark
keys c
has "$(since A ${M[A]})" "key=46 state=1" "the key 'c' still reaches the first keyboard of A after the second one was released"
hasnot "$(since A ${M[A]})" "kb2 key" "COUNTER-PROOF: the released second keyboard gets nothing (release removed only its own id)"
hasnot "$(since B ${M[B]})" "key=" "... and not to B"
# the wheel: pointer is still over A
mark
printf 'mouse_move 0 0 1\nmouse_move 0 0 1\nmouse_move 0 0 -1\n' > "$TMPD/w.txt"
python3 tools/wm/monitor.py "$SOCK" "$TMPD/w.txt" 0.5 > /dev/null 2>&1
sleep 2
sa=$(since A ${M[A]})
has "$sa" "ptr axis axis=0 value=10" "wheel notch toward the user: wl_pointer.axis vertical +10"
has "$sa" "ptr axis axis=0 value=-10" "wheel notch away: wl_pointer.axis vertical -10"
hasnot "$(since B ${M[B]})" "ptr axis" "COUNTER-PROOF: B (pointer is not on it) got no axis"
# Event times must be CLOCK_MONOTONIC ms like the client's clock: Firefox maps a stamp that is ahead of its clock to ~49 days ago
# and drops the touchpad pan gestures (r1716). Tick-based stamps (old wayd) run against that clock with a boot-dependent offset.
aheads=$(L A | grep -aoE 'ptr (button|axis) .* ahead=-?[0-9]+' | grep -aoE 'ahead=-?[0-9]+' | cut -d= -f2)
worst=$(sort -n <<< "$aheads" | tail -1)
oldest=$(sort -n <<< "$aheads" | head -1)
[ -n "$worst" ] && [ "$worst" -le 0 ] && [ "$oldest" -ge -1000 ] \
    && ok "pointer event times are CLOCK_MONOTONIC: never ahead of the client clock (max ahead ${worst} ms, oldest ${oldest} ms)" \
    || bad "pointer event times vs client CLOCK_MONOTONIC: max ahead '${worst}' ms (must be <= 0), oldest '${oldest}' ms (>= -1000)"
# the pointer leaves: click on the empty desktop
mark
klick 900 600
has "$(since A ${M[A]})" "ptr leave" "A: wl_pointer.leave when the pointer left the window"
[ "$(lastform "$(wmforms $WMF)")" = 0 ] && ok "the cursor is the arrow again over the empty desktop (the text form belongs to A's window)" \
    || bad "last window server form over the desktop is '$(lastform "$(wmforms $WMF)")', expected 0"

echo "== 6. keysyms: what a real client makes of the keys (libxkbcommon on the host) =="
mark
keys shift-a 1 shift-1 ctrl-c ret left up delete
since A ${M[A]} | grep -aE "^wlin\[A\]: (mods|key) " > "$TMPD/keys.txt"
syms=$(python3 tools/wayland/keycheck.py us < "$TMPD/keys.txt")
note "$syms"
[ "$syms" = "syms: A 1 exclam Ctrl+c Return Left Up Delete" ] \
    && ok "A, 1, ! (Shift+1), Ctrl+c, Return, Left, Up, Delete -- the keysyms of the US keymap (arrows and Delete arrive as ESC sequences)" \
    || bad "keysyms: '$syms', expected 'A 1 exclam Ctrl+c Return Left Up Delete'"
has "$(cat "$TMPD/keys.txt")" "mods serial=" "wl_keyboard.modifiers events came with the keys"
has "$(cat "$TMPD/keys.txt" | grep -a 'depressed=4')" "depressed=4" "Ctrl is xkb mask 4"
ser1=$(grep -ao "serial=[0-9]*" "$TMPD/keys.txt" | tr -dc '0-9\n' | sort -n | uniq -d | head -1)
[ -z "$ser1" ] && ok "every event of these keys has its own serial" || bad "serial $ser1 appears twice"

# DevTools keys: F12 is a window manager shortcut and Ctrl+Shift+letter used to lose its Shift; a Linux client gets both now
mark
keys f12 ctrl-shift-i ctrl-tab
since A ${M[A]} | grep -aE "^wlin\[A\]: (mods|key) " > "$TMPD/keys2.txt"
syms2=$(python3 tools/wayland/keycheck.py us < "$TMPD/keys2.txt")
note "$syms2"
[ "$syms2" = "syms: F12 Ctrl+I Ctrl+Tab" ] \
    && ok "F12, Ctrl+Shift+I and Ctrl+Tab reach the client (DevTools shortcuts, tab switching)" \
    || bad "devtools keys: '$syms2', expected 'F12 Ctrl+I Ctrl+Tab'"
has "$(grep -a 'depressed=5' "$TMPD/keys2.txt")" "depressed=5" "Ctrl+Shift+I carries Shift (xkb mask 1) and Ctrl (4)"

# Ctrl+Backspace: the plain octet 8 lost its Ctrl, so browsers deleted one character instead of the word
mark
keys ctrl-backspace backspace
since A ${M[A]} | grep -aE "^wlin\[A\]: (mods|key) " > "$TMPD/keysbs.txt"
symsbs=$(python3 tools/wayland/keycheck.py us < "$TMPD/keysbs.txt")
[ "$symsbs" = "syms: Ctrl+BackSpace BackSpace" ] \
    && ok "Ctrl+Backspace keeps its Ctrl, plain Backspace stays plain" \
    || bad "backspace: '$symsbs', expected 'Ctrl+BackSpace BackSpace'"

# Enter with a modifier: the plain octet 13 lost it, so Shift+Enter sent the message instead of breaking the line
mark
keys shift-ret ctrl-ret ctrl-shift-ret shift-kp_enter ret
since A ${M[A]} | grep -aE "^wlin\[A\]: (mods|key) " > "$TMPD/keys3.txt"
enters=$(awk '/mods serial=/ { sub(/.*depressed=/, ""); m = $1 + 0 } /key=28 state=1/ { printf "%s%d", sep, m; sep = " " }' "$TMPD/keys3.txt")
[ "$enters" = "1 4 5 1 0" ] \
    && ok "Shift, Ctrl, Ctrl+Shift and Shift+keypad Enter keep their modifiers; the plain Enter after them has none" \
    || bad "modifier masks at Enter: '$enters', expected '1 4 5 1 0'"

echo "== 7. the clipboard =="
# A copied at its first key press (the Shift of 'shift-a', serial of that key)
sa=$(L A)
has "$sa" "set_selection serial=" "A: set_selection with the serial of a key press"
has "$sa" "selection offers=2" "A (focused) is told the selection too (its own offer, 2 types)"
mark
focusclick B 2
sb=$(since B ${M[B]})
has "$sb" "kb enter" "B got the focus"
has "$sb" "offer mime=text/plain;charset=utf-8" "B: wl_data_offer.offer text/plain;charset=utf-8 (A's source)"
has "$sb" "paste=hello-from-A" "B received the text THROUGH A (receive with a descriptor, source.send): hello-from-A"
has "$(L A)" "source send mime=text/plain;charset=utf-8 wrote=12" "A: wl_data_source.send reached it with a descriptor and A wrote 12 octets"
has "$sb" "sysclip=hello-from-A" "WL -> SYSTEM: the ${BRAND_PRODUCT} clipboard holds A's text (read by a native system call)"
lz=$(grep -a 'sysclip first=' <<< "$sb" | head -1)
fz=$(grep -a 'sysclip foreignfill=' <<< "$sb" | head -1)
f0=$(sed -E 's/.*fills0=(-?[0-9]+).*/\1/' <<< "$fz")
ff=$(sed -E 's/.*foreignfill=(-?[0-9]+).*/\1/' <<< "$fz")
l1=$(sed -E 's/.*first=(-?[0-9]+).*/\1/' <<< "$lz")
lt=$(sed -E 's/.* tries=([0-9]+).*/\1/' <<< "$lz")
lo=$(sed -E 's/.* offers=([0-9]+).*/\1/' <<< "$lz")
lf=$(sed -E 's/.* fills=([0-9]+).*/\1/' <<< "$lz")
[ "${lo:-0}" -ge 1 ] && ok "deferred handover: the WL selection was only OFFERED to the system clipboard (offers=$lo)" || bad "no bus OFFER (offers='$lo')"
[ "${f0:-1}" = 0 ] && ok "COUNTER-PROOF: nothing was fetched from A before a native program asked (fills=0)" || bad "A was fetched eagerly (fills before the first read: '$f0')"
[ "${l1:-0}" -lt 0 ] && ok "the first native read of the offer is refused (first=$l1), not served stale" || bad "first read returned '$l1', expected an error"
[ "${lt:-0}" -ge 1 ] && ok "the reader waited for the owner ($lt polls) and then got the text" || bad "reader did not wait (tries='$lt')"
[ "${lf:-0}" -ge 1 ] && ok "the owner (wayd) FILLED the offer on demand (fills=$lf)" || bad "no bus FILL (fills='$lf')"
[ "${ff:-0}" -lt 0 ] && ok "COUNTER-PROOF: a foreign process cannot fill somebody else's offer (r=$ff)" || bad "foreign fill was accepted or silent (r='$ff')"
# the system clipboard -> Wayland
mark
keys f9
sb=$(since B ${M[B]})
has "$sb" "native clip_set r=0" "a native program (B, by the bus call) copied 'native-says-hi'"
has "$sb" "paste=native-says-hi" "SYSTEM -> WL: B was offered it and pasted it"
echo "== 7a. images: image/png through the bridge, both ways =="
PNG_HASH=$(python3 - <<'PY'
n, h = 300000, 0xcbf29ce484222325
for i in range(n):
    h = ((h ^ ((i * 131 + (i >> 8) * 7 + 13) & 255)) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
print('%016x' % h)
PY
)
PNG_ENDS="len=300000 fnv=$PNG_HASH"
# SYSTEM -> WL: a native program (B, F1) puts an image into the system clipboard; B is offered it and pastes it chunk by chunk
mark
keys f1
sleep 6
sb=$(since B ${M[B]})
has "$sb" "png native set $PNG_ENDS" "a native program copied a 300000-octet image/png (segment + bus set)"
has "$sb" "offer mime=image/png" "SYSTEM -> WL: the clipboard image is offered to the Wayland client as image/png"
has "$sb" "png paste $PNG_ENDS" "... and receive(image/png) streamed all 300000 octets, the hash is the same"
# WL -> SYSTEM: A (F3) copies an image through a Wayland source; a native read must see it
focusclick A 1
mark
keys f3
sleep 5
has "$(since A ${M[A]})" "set_selection png serial=" "A copies an image through a wl_data_source that offers image/png (F3)"
has "$(since A ${M[A]})" "source send mime=image/png wrote=300000" "wayd asked the source for the image and A wrote all 300000 octets"
mark
keys f2
sleep 2
has "$(since A ${M[A]})" "png native get $PNG_ENDS" "WL -> SYSTEM: a native program reads the same image from the ${BRAND_PRODUCT} clipboard"
# the wrong serial
echo "== 7b. COUNTER-PROOFS of the clipboard =="
mark
focusclick C 0
keys x
sc=$(since C ${M[C]})
has "$sc" "set_selection serial=" "C: set_selection with a wrong serial"
has "$sc" "source cancelled" "... was REFUSED (wl_data_source.cancelled)"
hasnot "$(L B)$(L A)" "paste=evil" "... and nothing of it was offered to anybody"
# A copies again, then A dies: it exits at once, without destroying its source and without disconnecting
mark
focusclick A 1
keys f8
has "$(since A ${M[A]})" "set_selection serial=" "A copies again (F8)"
mark
keys f6
has "$(since A ${M[A]})" "exit now" "A dies (exit without a word to the compositor)"
sleep 3
mark
focusclick B 2
sb=$(since B ${M[B]})
has "$sb" "selection=none" "the owner died: the selection is EMPTY for the next client (B)"
hasnot "$sb" "paste=hello-from-A" "... no ghost of the dead owner is offered"
mark
keys a
has "$(since B ${M[B]})" "key=30 state=1" "wayd still works after the client died (no hang): B gets keys"

echo "== 7c. drag and drop between two windows (wl_data_device.start_drag): B drags text onto C =="
dragmove() { # x0,y0 x1,y1: press at the first point, move, release at the second
    python3 tools/themestore/click.py "$1>$2" > "$TMPD/d.txt" 2>/dev/null
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/d.txt" > /dev/null 2>&1
    sleep 3
}
focusclick B 2
keys d
has "$(L B)" "dnd armed" "B: the D key armed the drag"
mark
dragmove "$(gx 2 40),$(gy 2 30)" "$(gx 0 40),$(gy 0 30)"
sb=$(since B ${M[B]}); sc=$(since C ${M[C]})
has "$sb" "dnd start_drag" "B: start_drag with the serial of the button press"
has "$sc" "dnd enter surface=ours" "C: wl_data_device.enter with its own surface when the pointer reached it"
has "$sc" "dnd offer source_actions=3" "C: the offer carries the source's actions (copy | move)"
has "$sb" "dnd source target=text/plain;charset=utf-8" "B: wl_data_source.target = the type C accepted"
has "$sb" "dnd source action=1" "B: wl_data_source.action = copy (C set_actions copy|move, preferred copy)"
has "$sc" "dnd drop" "C: wl_data_device.drop on the release"
has "$sc" "dnd text=hello-from-B" "C: received the dragged text through the offer: hello-from-B"
has "$sb" "dnd source drop_performed" "B: dnd_drop_performed"
has "$sb" "dnd source finished" "B: dnd_finished after C called finish"
hasnot "$sb" "source cancelled" "B: the source was NOT cancelled by a successful drop"
echo "== 7d. the drag icon: the picture B hands to start_drag hangs at the pointer while the button is held =="
# the icon is a 32x32 magenta square attached with the offset (-20,-20): it covers the pointer tip and reaches up and to the left
icon_px() { # ppm x y  -> the colour of that screen pixel
    python3 - "$1" "$2" "$3" <<'PYEOF'
import sys
f = open(sys.argv[1], 'rb').read()
x, y = int(sys.argv[2]), int(sys.argv[3])
w, h = int(f.split(None, 4)[1]), int(f.split(None, 4)[2])
i = len(f) - w * h * 3 + (y * w + x) * 3
print(tuple(f[i:i + 3]))
PYEOF
}
focusclick B 2
keys d
mark
python3 tools/themestore/click.py "$(gx 2 40),$(gy 2 30)>$(gx 0 40),$(gy 0 30)>$(gx 0 90),$(gy 0 60)" | head -n -3 > "$TMPD/d1.txt"
python3 tools/wm/monitor.py "$SOCK" "$TMPD/d1.txt" > /dev/null 2>&1
sleep 3
printf 'screendump %s\n' "$TMPD/icon.ppm" | timeout 20 socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
sleep 2
lm=$(since C ${M[C]} | grep -a "dnd motion" | tail -1)
PX=$(( $(gx 0 0) + $(num "$lm" x) )); PY=$(( $(gy 0 0) + $(num "$lm" y) ))
note "pointer at screen ($PX,$PY), from the last dnd motion of C: '$lm'"
has "$(since B ${M[B]})" "dnd start_drag" "B started the drag with an icon surface"
has "$(icon_px "$TMPD/icon.ppm" $((PX - 10)) $((PY - 10)))" "(255, 0, 255)" "the icon is drawn up-left of the pointer (offset -20,-20 of its attach)"
hasnot "$(icon_px "$TMPD/icon.ppm" $((PX + 25)) $((PY + 25)))" "(255, 0, 255)" "COUNTER-PROOF: no icon pixels right and below the pointer, beyond the 32x32 square"
printf 'mouse_button 0\nwarte 2\n' > "$TMPD/d2.txt"
python3 tools/wm/monitor.py "$SOCK" "$TMPD/d2.txt" > /dev/null 2>&1
sleep 3
printf 'screendump %s\n' "$TMPD/icon2.ppm" | timeout 20 socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
sleep 2
hasnot "$(icon_px "$TMPD/icon2.ppm" $((PX - 10)) $((PY - 10)))" "(255, 0, 255)" "the icon is gone when the drag has ended (button released)"
# release over the empty desktop: the source is cancelled and nobody is dropped on
focusclick B 2
keys d
mark
dragmove "$(gx 2 40),$(gy 2 30)" "900,600"
sb=$(since B ${M[B]}); sc=$(since C ${M[C]})
has "$sb" "source cancelled" "release over the empty desktop: B's source gets cancelled (a browser tears the tab out)"
hasnot "$sc" "dnd drop" "COUNTER-PROOF: no drop reached C"

echo "== 8. the locked screen =="
mark
keys f10
has "$(since B ${M[B]})" "lock on r=0 locker=0" "B locks the screen (osum_sperre) and is the locker"
mark
keys a b
klick $(gx 2 40) $(gy 2 30)
hasnot "$(since B ${M[B]})" "key=" "LOCKED: no key reached the window"
hasnot "$(since B ${M[B]})" "ptr " "LOCKED: no pointer event reached the window"
# without this the two checks above could pass or fail on input that arrived after the lock had already ended
hasnot "$(since B ${M[B]})" "lock off" "the screen was still locked while the keys and the click were sent"
for _ in $(seq 60); do L B | grep -qa "lock off r=0" && break; sleep 1; done
sleep 2
has "$(since B ${M[B]})" "lock off r=0" "the screen is unlocked again (by the program that locked it)"
mark
keys a
has "$(since B ${M[B]})" "key=30 state=1" "after the unlock the keys arrive again"

echo "== 9. the layout switch =="
mark
keys ctrl-alt-l
sleep 3
FSIZE_DE=$(( $(stat -c%s "$TMPD/km/keymap-de.xkb") + 1 ))
CRC_DE=$(python3 -c "import zlib;print('0x%08x'%zlib.crc32(open('$TMPD/km/keymap-de.xkb','rb').read()))")
has "$(since B ${M[B]} | grep -a 'keymap fmt')" "fmt=1 size=$FSIZE_DE crc=$CRC_DE" "B got the German keymap after Ctrl+Alt+L"
mark
keys z semicolon shift-1
since B ${M[B]} | grep -aE "^wlin\[B\]: (mods|key) " > "$TMPD/dekeys.txt"
syms=$(python3 tools/wayland/keycheck.py de < "$TMPD/dekeys.txt")
note "$syms"
[ "$syms" = "syms: y odiaeresis exclam" ] && ok "z -> y, ; -> o-umlaut (UTF-8 over two octets), Shift+1 -> ! on the German layout" \
    || bad "German keysyms: '$syms', expected 'y odiaeresis exclam'"
keys ctrl-alt-l

echo "== 10. idle with three windows open =="
mark
keys f5
sleep 8
# Window events wake wayd through WM_EVENTFD: measured 3112 calls, a wayd that polls every 10 ms makes 12073.
ID3=$(since B ${M[B]} | grep -a 'idle syscalls=' | tail -1)
note "$ID3"
n3=$(num "$ID3" syscalls)
[ -n "$n3" ] && [ "$n3" -lt 6000 ] && ok "three windows open, nobody touching: the whole system made $n3 system calls in 5 s (wayd sleeps until an event)" \
    || bad "idle with three windows: '$ID3'"

printf 'quit\n' | socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
wait "$QPID" 2>/dev/null
clean > "$TMPD/ser.klar"
if [ -n "${KEEPSER:-}" ]; then cp "$TMPD/ser.klar" "$KEEPSER"; fi
echo "WL-INPUT: $pass passed, $fail failed"
[ "$fail" = 0 ]
