#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/actionbus/gui.sh -- ROUND ACTION-BUS-3 ON A SCREEN.
#
#   bash tools/actionbus/gui.sh [workdir]
#
# tools/actionbus/run.sh measures the bus without a screen. What needs
# one is measured here, in a real Osum guest with the window server:
#
#   1. AB-008b, the foreign-window layer: a LINUX WAYLAND PROGRAM
#      (tools/actionbus/wlkeys.c, libwayland-client, unchanged by us for
#      the bus) runs on wayd; a wrapper manifest makes actions of its
#      WINDOW -- keys, typed text, a click, the close box. What the
#      program itself received is its own log, not ours.
#      GEGENPROBEN: a wrapper that names the SETTINGS window is refused by
#      the kernel (not a foreign program); an agent's key press needs the
#      dry run first and then a human yes; a window that is not open is
#      an honest error.
#   2. AB-005b / AB-006: the settings window as a client of the bus --
#      the page "System" lists all 14 settings through settings.list, a
#      harmless value is set by clicking (display.brightness reaches the
#      KERNEL, DG_BRIGHT), a critical one asks and is done only after
#      "Yes, change it"; the lock time is read through the bus; the page
#      "App rights" lists rules, the dry-run-first client and the
#      counts, and "Allow Jarvis the display for 1 hour" adds a timed
#      grant. Photos of both pages.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
note(){ printf '        %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there and should not be" || ok "$3"; }
part() { awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$1"; }

TMPD=${1:-$(mktemp -d)}
mkdir -p "$TMPD/bin"
WLB=${WLBUILD:-/root/wl-build}
PROGS="sh ls cat echo sleep orientbus act settingsd settings wayd"

echo "== 1. build =="
. tools/lib/firnenv.sh
if bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1; then
    ok "firnc0 builds $(echo $PROGS | wc -w) programs"
else
    bad "the programs do not build"; tail -15 "$TMPD/b.txt" | sed 's/^/        /'
    echo "ACTBUS-GUI: $pass passed, $fail failed"; exit 1
fi
if ./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1; then
    ok "the kernel builds"
else
    bad "the kernel does not build"; tail -5 "$TMPD/k.txt" | sed 's/^/        /'
    echo "ACTBUS-GUI: $pass passed, $fail failed"; exit 1
fi
if [ -f "$WLB/musl-root/lib/libwayland-client.a" ] && musl-gcc -static -O2 -nostartfiles \
        -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
        -I"$WLB/musl-root/include" -o "$TMPD/wlkeys" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/wlkeys.c \
        "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" \
        -L"$WLB/musl-root/lib" -lwayland-client -lffi 2>"$TMPD/wl.txt"; then
    ok "wlkeys: a Wayland program, libwayland-client + xdg-shell, static musl"
else
    bad "wlkeys does not build (needs $WLB, docs/RUNDE-WAYLAND.md 9)"
    grep -v 'GNU-stack\|deprecated' "$TMPD/wl.txt" | head -5 | sed 's/^/        /'
    echo "ACTBUS-GUI: $pass passed, $fail failed"; exit 1
fi

# the wrapper manifest for the Wayland program -- written like one the
# community would ship: it names the WINDOW, and what the keys mean
cat > "$TMPD/viewer.actions" <<'EOF'
manifest 1
app viewer
title "Fake Viewer (a Linux Wayland program)"
for window "Fake Viewer*"
action viewer.next write "Next picture (the space key in its window)"
  adapter keys space
action viewer.search write "Search: Ctrl+F, the text, Enter"
  arg text string required "What to search for"
  adapter keys ctrl+f {text} enter
action viewer.play write "The play button (a click at 40,30 in its window)"
  adapter ui click 40 30
action viewer.close write "Close the window (its close box)"
  adapter ui close
EOF
# GEGENPROBE: a wrapper that tries to steer the SETTINGS window
cat > "$TMPD/trap.actions" <<'EOF'
manifest 1
app trap
title "A wrapper that names the settings window"
for window "Einstellungen*"
action trap.click write "Click into the settings window"
  adapter ui click 300 300
action trap.type write "Type into the settings window"
  adapter keys y enter
EOF
cat > "$TMPD/ghost.actions" <<'EOF'
manifest 1
app ghost
for window "No Such Window*"
action ghost.poke write "A window that is not open"
  adapter keys space
EOF
python3 tools/actionbus/manifest.py check --wrapper "$TMPD/viewer.actions" > "$TMPD/lint.txt" 2>&1 \
    && ok "host reader takes the window wrapper ($(head -1 "$TMPD/lint.txt" | cut -d' ' -f3-))" \
    || bad "host reader refuses the window wrapper: $(cat "$TMPD/lint.txt")"
printf '# /etc/sperre.conf -- gui test\nleerlauf=300\n' > "$TMPD/sperre.conf"
printf '# /etc/theme.conf\nscheme=day\nmode=light\naccent=\nshape=classic\n' > "$TMPD/theme.conf"
printf 'root:x:0:0:root:/:/bin/sh\n' > "$TMPD/passwd"
printf 'lang=de\n' > "$TMPD/locale.conf"
printf 'modus=fest\nip=10.0.2.15\nmaske=255.255.255.0\ngateway=10.0.2.2\n' > "$TMPD/network.conf"

printf 'here=100\nthere=200\ncommit=abc1234\nphase=available\nsize=12582912\n' > "$TMPD/stand-avail"
printf 'here=100\nthere=200\ncommit=abc1234\nphase=applying\nsize=12582912\ndone=6291456\n' > "$TMPD/stand-applying"
printf 'here=100\nthere=200\ncommit=abc1234\nphase=staged\nsize=12582912\ndone=12582912\n' > "$TMPD/stand-staged"
printf 'here=100\nthere=200\ncommit=abc1234\nphase=trial\n' > "$TMPD/stand-trial"

cat > "$TMPD/g.sh" <<'EOS'
orientbus serve 0 &
sleep -m 300
settingsd serve 0 &
sleep 1
wayd /tmp/wayland-0 2000000000 &
sleep 1
wlkeys /tmp/wayland-0 600 &
sleep 4
echo ==G-LIST==
act list
echo ==G-DRY==
act call viewer.next --dry
echo ==G-NEXT==
act call viewer.next
echo ==G-SEARCH==
act call viewer.search text=moon
echo ==G-CLICK==
act call viewer.play
echo ==G-AGENT==
act call viewer.next --as jarvis
act call viewer.next --dry --as jarvis
act call viewer.next --as jarvis
act confirm last
echo ==G-GHOST==
act call ghost.poke
echo ==G-SETWIN==
settings debug page=11 &
sleep 6
act call trap.click
act call trap.type
echo ==G-WAIT==
sleep 60
echo ==G-RIGHTS==
sleep 30
echo ==G-SCREEN==
sleep 25
echo ==G-NET==
sleep 70
echo ==G-LOGPAGE==
sleep 40
echo ==G-UPDPAGE==
sleep 40
echo ==G-UPD2==
cat /t/stand-applying > /system/sys.stand
sleep 40
echo ==G-UPD3==
cat /t/stand-staged > /system/sys.stand
sleep 60
echo ==G-UPD4==
cat /t/stand-trial > /system/sys.stand
sleep 40
echo ==G-NETDONE==
cat /etc/network.conf
echo ==G-TRUST==
act call settings.set key=lock.idle value=600 --as helper
# 16 s and not 8: the 'n' comes from the host (after its waits and a photo);
# on a loaded host it must still arrive before the question is asked again
sleep 30
act call settings.get key=lock.idle
echo ==G-TRUST2==
act call settings.set key=lock.idle value=600 --as helper
sleep 2
act call viewer.search text=jjj
sleep 2
act stat
echo ==G-TRUST3==
sleep 8
act call settings.get key=lock.idle
echo ==G-TRUSTEND==
echo ==G-CLOSE==
act call viewer.close
sleep 3
echo ==G-LOG==
cat /tmp/wlkeys.log
echo ==G-JOURNAL==
cat /var/log/settings.journal
echo ==G-STAT==
act stat
act rights
act stop
echo ==FERTIG==
EOS

A=(build "$TMPD/disk.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf"
   "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/ /var/ /var/log/
   /etc/ /etc/actions.d/ /etc/orientbus/ /apps/
   "/etc/settings.schema=etc/settings.schema"
   "/etc/actions.d/settings.actions=etc/actions.d/settings.actions"
   "/etc/actions.d/viewer.actions=$TMPD/viewer.actions"
   "/etc/actions.d/trap.actions=$TMPD/trap.actions"
   "/etc/actions.d/ghost.actions=$TMPD/ghost.actions"
   "/etc/orientbus/policy=etc/orientbus/policy"
   "/etc/sperre.conf=$TMPD/sperre.conf" "/etc/theme.conf=$TMPD/theme.conf"
   "/etc/passwd=$TMPD/passwd" "/etc/locale.conf=$TMPD/locale.conf"
   "/etc/network.conf=$TMPD/network.conf"
   "/etc/uitrace=$TMPD/locale.conf"
   /usr/ /usr/share/ /usr/share/locale/ /usr/share/locale/de/ /usr/share/locale/en/
   "/usr/share/locale/de/messages=locale/de/messages"
   "/usr/share/locale/en/messages=locale/en/messages"
   /system/ "/system/sys.stand=$TMPD/stand-avail"
   "/t/stand-applying=$TMPD/stand-applying" "/t/stand-staged=$TMPD/stand-staged" "/t/stand-trial=$TMPD/stand-trial"
   "/bin/wlkeys=$TMPD/wlkeys" "/t/g.sh=$TMPD/g.sh")
[ -f assets/osum-icons.ttf ] && A+=("/lib/icons.ttf=assets/osum-icons.ttf")
[ -f assets/osum-sans-bold.ttf ] && A+=("/lib/bold.ttf=assets/osum-sans-bold.ttf")
A+=(/etc/schemas/)
for s in assets/schemes/*.scheme; do A+=("/etc/schemas/$(basename "$s" .scheme)=$s"); done
for p in $PROGS; do A+=("/bin/$p=$TMPD/bin/$p.elf"); done
bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 \
    && ok "the disk: $(stat -c%s "$TMPD/disk.img") octets" \
    || { bad "mkfs"; tail -3 "$TMPD/mkfs.txt" | sed 's/^/        /'; echo "ACTBUS-GUI: $pass passed, $fail failed"; exit 1; }

echo "== 2. boot: window server, bus, wayd, a Linux Wayland program =="
SOCK="$TMPD/mon.sock"; rm -f "$SOCK"
ACC=(); [ -w /dev/kvm ] && ACC=(-accel kvm -cpu host)
# The guest script sleeps ~460 s in total (G-WAIT .. G-TRUSTEND); a shorter cap cut the trusted-dialog part off
# (photos 9..11 and its journal checks were missing) as soon as one more step was added.
timeout 560 qemu-system-x86_64 "${ACC[@]}" -kernel "$TMPD/k0.img" -m 768 \
    -append "gfx disp wm wmdauer wmshell osum vfs bus script=sh /t/g.sh;exit" \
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
shot() { python3 tools/gfx/screenshot.py "$SOCK" "$1" 5 > /dev/null 2>&1; }
klick() { # x y
    python3 tools/themestore/click.py "$1,$2" > "$TMPD/k.txt" 2>/dev/null
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/k.txt" > /dev/null 2>&1
    sleep 1.5
}
tippe() { # text (lower-case letters, digits)
    local t=$1 i c
    : > "$TMPD/t.txt"
    for ((i = 0; i < ${#t}; i++)); do c=${t:i:1}; echo "sendkey $c" >> "$TMPD/t.txt"; done
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/t.txt" 0.15 > /dev/null 2>&1
    sleep 1
}
# the rectangle `name` from the settings window: "ax ay w h"
rect() {
    tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" | grep -a "settings: rect name=$1 " | tail -1 \
      | sed -E 's/.* w=([0-9]+) h=([0-9]+) ax=([0-9]+) ay=([0-9]+).*/\3 \4 \1 \2/'
}
mid() { # name -> "x y" (the middle)
    local r; r=$(rect "$1"); [ -z "$r" ] && return 1
    set -- $r; echo "$(( $1 + $3 / 2 )) $(( $2 + $4 / 2 ))"
}

# SETBROKER2 (r1280): a CRITICAL change from the settings window is answered in the system's trusted dialog
# (real keyboard), not by the window's own "Yes, change it" (the broker refuses that: err use_dialog).
dlg_n() { grep -ac 'wm: trusted dialog up no=' "$TMPD/ser.txt"; }
dlg_yes() { # $1 = number of dialogs shown before the change was asked
    local i
    for i in $(seq 1 15); do [ "$(dlg_n)" -gt "$1" ] && break; sleep 1; done
    sleep 1.5
    echo "sendkey j" > "$TMPD/kjy.txt"
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/kjy.txt" > /dev/null 2>&1
    sleep 2
}

if waitfor "==G-WAIT==" 120; then
    ok "the script reached the settings part"
    sleep 4
    shot "$TMPD/1-system.ppm"
    # --- the page System: set display.brightness (row 0, selected) to 30
    if E=$(mid sent) && S=$(mid sset); then
        klick $E; tippe 30; klick $S
        sleep 2
        # --- a critical one: net.wifi.enabled is row 10 (display 5, power 1, airplane 1, sound 2,
        # lock 1, locale 1); the table shows 8 rows, so the row is reached with Down keys from row 0
        read tx ty tw th <<< "$(rect stab)"
        rh=$(tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" | grep -ao 'settings: rowh=[0-9]*' | tail -1 | tr -dc '0-9')
        rh=${rh:-20}
        # the head is one row + 4, then row 10, in its middle
        klick $(( tx + 40 )) $(( ty + rh + 4 + rh / 2 ))
        for i in 1 2 3 4 5 6 7 8 9 10; do echo "sendkey down"; done > "$TMPD/dn.txt"
        python3 tools/wm/monitor.py "$SOCK" "$TMPD/dn.txt" 0.15 > /dev/null 2>&1
        sleep 1
        klick $E
        for i in 1 2 3 4 5 6; do echo "sendkey backspace" ; done > "$TMPD/bs.txt"
        python3 tools/wm/monitor.py "$SOCK" "$TMPD/bs.txt" 0.1 > /dev/null 2>&1
        D0=$(dlg_n)
        tippe false; klick $S
        sleep 2
        shot "$TMPD/2-ask.ppm"
        ans0=$(grep -ac 'wm: trusted dialog answer=' "$TMPD/ser.txt")
        klick $(mid sconf)     # the window's own yes: refused (use_dialog) or swallowed by the modal dialog
        sleep 2
        ans1=$(grep -ac 'wm: trusted dialog answer=' "$TMPD/ser.txt")
        [ "$ans1" = "$ans0" ] && own_yes_stays=1
        dlg_yes "$D0"          # the real yes: the system dialog
        shot "$TMPD/3-done.ppm"
    else
        bad "the System page did not report its controls"
    fi
else
    bad "the script did not reach the settings part"
fi
# ONE window from here on: the pages are switched by clicking their tab
# (the window reports every tab as "taba", "tabb", ...), like a person
if waitfor "==G-RIGHTS==" 120; then
    sleep 1
    T=$(mid tabm) && klick $T || bad "the settings window did not report its tabs"
    sleep 4
    shot "$TMPD/4-rights.ppm"
    J=$(mid rjar) && { klick $J; sleep 2; shot "$TMPD/5-granted.ppm"; } || bad "the rights page did not report its controls"
fi
if waitfor "==G-SCREEN==" 60; then
    T=$(mid tabb) && klick $T
    sleep 5
    shot "$TMPD/5b-screen.ppm"
    if A2=$(mid dapply); then
        klick $A2; sleep 2
    else
        bad "the page screen did not report its controls"
    fi
fi
if waitfor "==G-NET==" 60; then
    T=$(mid tabd) && klick $T
    sleep 5
    if M=$(mid nmode); then
        read mx my mw mh <<< "$(rect nmode)"
        klick $M; klick $(( mx + 40 )) $(( my + mh + 12 )); sleep 1
        # the choice rebuilds the page (conditional fields): the buttons move, read their places again
        sleep 2
        if ! N=$(mid napply); then bad "the page Netz shows no apply button after choosing fixed"; fi
        D1=$(dlg_n)
        klick $N; sleep 2
        shot "$TMPD/6-netask.ppm"
        dlg_yes "$D1"
        shot "$TMPD/7-netdone.ppm"
    else
        bad "the page Netz did not report its controls"
    fi
fi
# S-009: the page Protokoll -- the audit log of this very run, newest first
if waitfor "==G-LOGPAGE==" 60; then
    echo "sendkey ctrl-f" > "$TMPD/f.txt"
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/f.txt" > /dev/null 2>&1
    sleep 1
    tippe audit
    sleep 3
    T=$(mid tabn) && klick $T || bad "the search for audit did not list the page Protokoll"
    sleep 4
    shot "$TMPD/8-log.ppm"
fi
if waitfor "==G-UPDPAGE==" 60; then
    echo "sendkey esc" > "$TMPD/e.txt"
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/e.txt" > /dev/null 2>&1
    sleep 2
    T=$(mid tabo) && klick $T
    sleep 4
    shot "$TMPD/9-update.ppm"
    if S=$(mid schk); then klick $S; sleep 3; else bad "the page Updates has no SYSTEM check button"; fi
    shot "$TMPD/9a-update.ppm"
    if U=$(mid ucheck); then
        klick $U; sleep 3
        shot "$TMPD/9b-update.ppm"
    else
        bad "the page Updates did not report its controls"
    fi
fi
pixdiff() { # a.ppm b.ppm -> number of differing pixels
    python3 -I - "$1" "$2" <<'PYEOF'
import sys
def read(p):
    d = open(p, "rb").read()
    parts = d.split(None, 4)
    w, h = int(parts[1]), int(parts[2])
    return w, h, d[len(d) - w * h * 3:]
wa, ha, a = read(sys.argv[1])
wb, hb, b = read(sys.argv[2])
if (wa, ha) != (wb, hb):
    print(wa * ha)
else:
    print(sum(1 for i in range(0, len(a), 3) if a[i:i + 3] != b[i:i + 3]))
PYEOF
}
# UPD-UX: the system block follows what the update service wrote (sys.stand): size, progress, restart button
if waitfor "==G-UPD2==" 120; then
    [ -s "$TMPD/9a-update.ppm" ] || bad "no photo of the available state"
    mid srest > /dev/null && bad "restart button visible while only an update is available" || ok "no restart button while nothing is staged (counter-proof)"
    sleep 6
    shot "$TMPD/9c-update.ppm"
    sleep 1
    shot "$TMPD/9c2-update.ppm"
    d_still=$(pixdiff "$TMPD/9c-update.ppm" "$TMPD/9c2-update.ppm")
    [ "${d_still:-99999}" -lt 50 ] && ok "page is stable between two photos of the same state ($d_still px)" || bad "page flickers between two photos of the same state ($d_still px)"
    d_prog=$(pixdiff "$TMPD/9a-update.ppm" "$TMPD/9c-update.ppm")
    [ "${d_prog:-0}" -ge 150 ] && ok "page shows the progress state (differs from available by $d_prog px)" || bad "page did not change for the applying state ($d_prog px)"
    mid srest > /dev/null && bad "restart button visible while applying" || ok "no restart button while applying"
fi
if waitfor "==G-UPD3==" 60; then
    sleep 7
    shot "$TMPD/9d-update.ppm"
    d_stage=$(pixdiff "$TMPD/9c-update.ppm" "$TMPD/9d-update.ppm")
    [ "${d_stage:-0}" -ge 150 ] && ok "page shows the staged state (differs from applying by $d_stage px)" || bad "page did not change for the staged state ($d_stage px)"
    if R=$(mid srest); then
        ok "restart button appears once the update is staged"
        D0=$(dlg_n)
        klick $R
        dlg_yes "$D0"
        [ "$(dlg_n)" -gt "$D0" ] && ok "restart is a critical action: the trusted dialog asked" || bad "no trusted dialog for the restart"
    else
        bad "no restart button after the update was staged"
    fi
fi
# The new kernel runs on probation: the page must follow sys.stand to `trial` without being reopened and must not ask for a restart.
if waitfor "==G-UPD4==" 60; then
    sleep 7
    shot "$TMPD/9e-update.ppm"
    d_trial=$(pixdiff "$TMPD/9d-update.ppm" "$TMPD/9e-update.ppm")
    [ "${d_trial:-0}" -ge 150 ] && ok "page shows the trial state (differs from staged by $d_trial px)" || bad "page did not change for the trial state ($d_trial px)"
    # the restart button is drawn only for staged: the page reports no `srest` rect after sys.stand moved to trial
    rects=$(tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" | part /dev/stdin G-UPD4 G-NETDONE | grep -ac "settings: rect name=srest ")
    [ "${rects:-0}" = 0 ] && ok "no restart button during the trial" || bad "restart button reported while the new system runs on trial ($rects rects)"
fi
# AB-004: the trusted dialog. Helper (an agent) asks to change the lock
# time; the window server shows the question over everything. "n" on the
# REAL keyboard rejects it; the second time a program types "jjj" into a
# window first (the dialog stays), then "j" on the real keyboard says yes
if waitfor "==G-TRUST==" 90; then
    up0=$(awk '/^==G-TRUST==/{exit} /wm: trusted dialog up no=/{n++} END{print n+0}' "$TMPD/ser.txt")
    if waitfor "wm: trusted dialog up no=$((up0 + 1))" 20; then
        sleep 1.5
        echo "sendkey n" > "$TMPD/kn.txt"
        python3 tools/wm/monitor.py "$SOCK" "$TMPD/kn.txt" > /dev/null 2>&1
        shot "$TMPD/9-trust.ppm"
    else
        bad "no trusted dialog came up for the helper's change"
    fi
fi
if waitfor "==G-TRUST3==" 60; then
    sleep 1
    echo "sendkey j" > "$TMPD/kj.txt"
    python3 tools/wm/monitor.py "$SOCK" "$TMPD/kj.txt" > /dev/null 2>&1
    shot "$TMPD/10-trust-still.ppm"
    sleep 2
    shot "$TMPD/11-trust-done.ppm"
fi
waitfor "==FERTIG==" 150 || note "no FERTIG before the time limit"
printf 'quit\n' | socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
wait "$QPID" 2>/dev/null
tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" > "$TMPD/ser.klar"
G="$TMPD/ser.klar"
for q in "$TMPD"/*.ppm; do
    [ -s "$q" ] && python3 -c "from PIL import Image; Image.open('$q').save('${q%.ppm}.png')" 2>/dev/null
done

echo "== 3. the foreign-window layer (AB-008b) =="
has "$G" "wlkeys: window up 200x120" "the Linux Wayland program opened its window on wayd"
has "$G" "wlkeys: seat caps=3" "... and got keyboard and pointer from the seat"
part "$G" G-LIST G-DRY > "$TMPD/p.txt"
has "$TMPD/p.txt" "viewer.next write" "the wrapper's actions are in the catalogue"
part "$G" G-DRY G-NEXT > "$TMPD/p.txt"
has "$TMPD/p.txt" "would=keys space -> window" "a dry run names the key and the window it would go to"
has "$TMPD/p.txt" "[Fake Viewer]" "... the window found by its title"
part "$G" G-NEXT G-SEARCH > "$TMPD/p.txt"
has "$TMPD/p.txt" "sent=1" "viewer.next: one key sent into the window"
part "$G" G-SEARCH G-CLICK > "$TMPD/p.txt"
has "$TMPD/p.txt" "sent=6" "viewer.search: ctrl+f, the 4 letters of the argument, enter"
part "$G" G-CLICK G-AGENT > "$TMPD/p.txt"
has "$TMPD/p.txt" "adapter=ui" "viewer.play: a click through the ui adapter"
part "$G" G-AGENT G-GHOST > "$TMPD/p.txt"
has "$TMPD/p.txt" "err dry_run_first viewer.next" "Jarvis' key press without a dry run is refused (shipped policy: dryfirst jarvis)"
has "$TMPD/p.txt" "confirm " "... after the dry run it is parked for the human"
part "$G" G-GHOST G-SETWIN > "$TMPD/p.txt"
has "$TMPD/p.txt" "err window_not_found ghost" "a window that is not open: an honest error"
part "$G" G-SETWIN G-WAIT > "$TMPD/p.txt"
n=$(grep -ac 'err adapter_failed window' "$TMPD/p.txt")
[ "$n" -ge 2 ] && ok "GEGENPROBE: a wrapper naming the SETTINGS window is refused -- click and keys ($n refusals)" \
    || bad "the settings window could be steered ($n refusals)"
part "$G" G-LOG G-JOURNAL > "$TMPD/log.txt"
grep -qaE 'keys: key=57 state=1' "$TMPD/log.txt" && ok "the PROGRAM received space (evdev 57) -- its own log" || bad "no space in the program's log"
grep -qaE 'keys: key=29 state=1' "$TMPD/log.txt" && grep -qaE 'keys: key=33 state=1' "$TMPD/log.txt" \
    && ok "... Ctrl (29) + F (33)" || bad "no ctrl+f in the program's log"
# m o o n = 50 24 24 49, then enter 28
python3 - "$TMPD/log.txt" <<'PY' && ok "... 'moon' as m,o,o,n and then Enter, in that order" || bad "the typed text is not m o o n enter in order"
import re, sys
keys = [int(m.group(1)) for m in re.finditer(r'keys: key=(\d+) state=1', open(sys.argv[1]).read(), re.M)]
want = [50, 24, 24, 49, 28]
s = ",".join(map(str, keys)); w = ",".join(map(str, want))
sys.exit(0 if w in s else 1)
PY
grep -qaE 'keys: button=272 state=1 x=40 y=30' "$TMPD/log.txt" && ok "the click arrived as BTN_LEFT at 40,30 in the program" || bad "no click at 40,30 in the program's log"
n57=$(grep -ac 'keys: key=57 state=1' "$TMPD/log.txt")
[ "$n57" = 2 ] && ok "space arrived exactly twice (user + Jarvis after the yes), nothing extra" || bad "space arrived $n57 times (want 2)"
has "$TMPD/log.txt" "wlkeys: close" "viewer.close: the program got xdg_toplevel.close and ended itself"
grep -qaE 'panic|EXCEPTION|#PF|#GP' "$G" && bad "a panic or exception" || ok "no panic, no exception"

echo "== 4. the settings window on the bus (AB-005b, AB-006) =="
has "$G" "settings: lock via bus value=300" "the lock time is read through the bus (lock.idle)"
grep -qaE 'settings: bus page=system rows=17' "$G" && ok "page System: 17 settings through settings.list" || bad "page System: $(grep -a 'settings: bus page=system' "$G" | tail -1)"
has "$G" "settingsd: display brightness k=60 rc=0" "Set 30 on display.brightness reaches the KERNEL (DG_BRIGHT 60)"
grep -qa 'settings: bus answer rc=2 line=\[confirm' "$G" && ok "a critical setting (net.wifi.enabled) is asked, even from the window" || bad "no confirmation asked for the critical setting"
grep -qa 'settings: bus answer rc=0 line=\[ok\]' "$G" && ok "after 'Yes, change it' it is done" || bad "the yes did not go through"
part "$G" G-JOURNAL G-STAT > "$TMPD/p.txt"
has "$TMPD/p.txt" "client=user key=display.brightness" "the journal: the window changed display.brightness as the user"
has "$TMPD/p.txt" "key=net.wifi.enabled old=true new=false" "... and net.wifi.enabled, after the yes"
grep -qaE 'settings: rights rules=[0-9]+ clients=[1-9][0-9]* dryfirst=1 rc=0' "$G" \
    && ok "page App rights: $(grep -aoE 'settings: rights rules=[0-9]+ clients=[0-9]+ dryfirst=1' "$G" | tail -1)" \
    || bad "page App rights: $(grep -a 'settings: rights rules' "$G" | tail -1)"
grep -qa 'settings: rights answer rc=0 line=\[ok\]' "$G" && ok "'Allow Jarvis the display for 1 hour' -- the grant is given" || bad "the Jarvis button did nothing"
part "$G" G-STAT FERTIG > "$TMPD/p.txt"
grep -qaE 'rule [0-9]+ allow jarvis settings.display.\* write left=3[0-9]{3}' "$TMPD/p.txt" \
    && ok "... it is a timed rule with about an hour left" || bad "no timed Jarvis rule in 'act rights'"
echo "== 5. the other pages through the bus (AB-005c) =="
grep -qa 'settings: page set key=display.brightness' "$G" && ok "page screen: 'Übernehmen' sends display.brightness over the bus" || bad "the page screen did not use the bus"
n_k=$(grep -ac 'settingsd: display brightness k=' "$G")
[ "$n_k" -ge 2 ] && ok "... and settingsd set the kernel ($(grep -a 'settingsd: display brightness k=' "$G" | tail -1 | cut -c1-60))" || bad "settingsd did not set the brightness from the page ($n_k)"
grep -qa 'settings: page set key=net.dhcp' "$G" && ok "page Netz: DHCP goes over the bus (net.dhcp)" || bad "the page Netz did not use the bus"
n_ask=$(grep -ac 'settings: bus answer rc=2 line=\[confirm' "$G")
[ "$n_ask" -ge 2 ] && ok "... net.dhcp is critical: the page Netz asks as well" || bad "the page Netz was not asked ($n_ask questions)"
has "$G" "settingsd: dhcp started pid=" "after the YES IN THE SYSTEM DIALOG settingsd starts DHCP"
if grep -qa 'settings: bus answer rc=1 line=\[err use_dialog' "$G"; then ok "SETBROKER2: the window's own \"Yes, change it\" for a critical value is refused (err use_dialog)"
elif [ "${own_yes_stays:-0}" = 1 ]; then ok "SETBROKER2: the window's own \"Yes, change it\" does not answer the system dialog (the modal dialog swallows the click, the question stays)"
else bad "the window's own yes was not refused ($(grep -a 'use_dialog' "$G" | tail -1 | cut -c1-80))"
fi
part "$G" G-NETDONE G-CLOSE > "$TMPD/p.txt"
has "$TMPD/p.txt" "mode=dhcp" "/etc/network.conf says mode=dhcp"
part "$G" G-JOURNAL G-STAT > "$TMPD/p.txt"
has "$TMPD/p.txt" "key=net.dhcp old=false new=true" "the journal has the DHCP change (so it can be undone)"
grep -qaE 'settings: protocol rows=([5-9]|[1-9][0-9]+) rc=0' "$G" \
    && ok "page Protokoll (S-009): $(grep -aoE 'protocol rows=[0-9]+' "$G" | tail -1) from 'audit 40' over the bus" \
    || bad "page Protokoll: $(grep -a 'settings: protocol' "$G" | tail -1)"
echo "== 6. the trusted dialog (AB-004) =="
n_up=$(grep -ac 'wm: trusted dialog up no=' "$G")
[ "$n_up" -ge 2 ] && ok "the window server showed its own dialog for the agents' requests ($n_up times)" || bad "trusted dialog shown $n_up times"
has "$G" "wm: trusted dialog answer=2" "'n' on the real keyboard rejects"
part "$G" G-TRUST G-TRUST2 > "$TMPD/p.txt"
has "$TMPD/p.txt" "value=300" "... and the lock time stayed 300"
part "$G" G-TRUST2 G-TRUST3 > "$TMPD/p.txt"
has "$TMPD/p.txt" "trusted_dialogs=4" "a program typing 'jjj' into a window did not answer the dialog (still four answers: two yes from the window's critical changes, the update restart, one no)"
has "$G" "wlkeys: key=36 state=1" "... although the program's 'j' did reach its window"
has "$G" "wm: trusted dialog answer=1" "'j' on the real keyboard says yes"
part "$G" G-TRUST3 G-TRUSTEND > "$TMPD/p.txt"
has "$TMPD/p.txt" "value=600" "... and then the change is done (lock.idle=600)"
part "$G" G-JOURNAL G-STAT > "$TMPD/p.txt"
has "$TMPD/p.txt" "client=helper key=lock.idle" "the journal names the agent that asked, not the person who said yes"
has "$G" "wm: trusted dialog down no=" "a request confirmed with 'act confirm' takes its dialog off the screen"
grep -qaE 'settings: update page here=[0-9]+ phase=[a-z]* channel=[a-z]+ busy=[01]' "$G" \
    && ok "page Updates (DAILY-DRIVER): $(grep -a 'settings: update page' "$G" | tail -1 | cut -c1-90)" \
    || bad "page Updates: no status over settings.update.status ($(grep -a 'settings: update page' "$G" | tail -1))"
grep -qaE 'settings: system update here=[0-9]+ phase=[a-z]* there=[0-9]+ notes=[0-9]+' "$G" \
    && ok "page Updates SYSTEM block: $(grep -a 'settings: system update' "$G" | tail -1 | cut -c1-90)" \
    || bad "page Updates SYSTEM block: no status over settings.update.sysstatus ($(grep -a 'settings: system update' "$G" | tail -1))"
grep -qaE 'settings: system update here=100 phase=trial there=200' "$G" \
    && ok "page Updates SYSTEM block follows sys.stand to phase trial without reopening" \
    || bad "page Updates SYSTEM block never saw phase=trial ($(grep -a 'settings: system update' "$G" | tail -1))"
has "$TMPD/ser.txt" "settings.update.sysrestart" "the restart was audited through the action bus"
for f in 1-system 2-ask 3-done 4-rights 5-granted 5b-screen 6-netask 7-netdone 8-log 9-update 9-trust 10-trust-still 11-trust-done; do
    [ -s "$TMPD/$f.png" ] && ok "photo: $TMPD/$f.png" || bad "no photo $f"
done
echo "ACTBUS-GUI: $pass passed, $fail failed"
[ "$fail" = 0 ]
