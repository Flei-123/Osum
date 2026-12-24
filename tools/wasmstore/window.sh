# SPDX-License-Identifier: GPL-2.0-only
# The Store window part of tools/wasmstore/run.sh (sourced): a person installs the WASM app from a signed source over
# HTTPS, opens it with the Store's button, uses it in German and dark mode, and removes it again. Uses run.sh's
# D, WASMHOST, PACKAGE, FONT, ok/bad/die and the Store gate's window helpers (tools/store/winlib.sh).

PORT=${WASMSTORE_PORT:-$(( 20000 + ($$ % 900) ))}
TMPD=$D
SHOTS=${WASMSTORE_SHOTS:-}
MODE=dark
RES=1024x768
SOCK=$D/mon.sock
MARK=1
# stored fetches the catalog with `ota`; without it the window lists nothing and the server sees no request.
WINDOW_PROGS="sleep mkdir orientbus stored store ota apprights"

window_programs() {
    bash tools/sync/build.sh "$D/bin" 0 $WINDOW_PROGS > "$D/wprog.log" 2>&1 \
        || die "window programs" "$D/wprog.log"
    "$FIRNC" -c --profile=app -o "$D/fetch.o" kernel/app/fetch.fi > "$D/fetch.log" 2>&1 \
        && ld -T kernel/user/user.ld -o "$D/bin/fetch.elf" "$D/fetch.o" >> "$D/fetch.log" 2>&1 \
        || die "fetch build" "$D/fetch.log"
    musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$D/setsess" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c 2> "$D/setsess.log" \
        || die "setsess build" "$D/setsess.log"
}

# The same signed source the headless part installs from, served over HTTPS.
window_source() {
    python3 tools/ota/mkcerts.py "$D/certs" ota.test 10.0.2.2 > "$D/certs.log" 2>&1 || die "certificates" "$D/certs.log"
    python3 tools/ota/server.py --wurzel "$D/dsrc" --port "$PORT" --cert "$D/certs/srv.pem" \
        --key "$D/certs/srv.key" --log "$D/server.log" > "$D/server.out" 2>&1 &
    SERVER_PID=$!
}

window_image() {
    printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/:/bin/sh\n' > "$D/passwd"
    printf 'root:x:0:\ntester:x:1000:\n' > "$D/group"
    printf 'installieren=admin\nentfernen=admin\nadmins=1000\nautoapps=nein\n' > "$D/store.conf"
    printf 'source=https://10.0.2.2:%s\nname=ota.test\nabstand=3600\nauto=nein\nfrist=15\n' "$PORT" > "$D/ota.conf"
    printf 'dryfirst jarvis\n' > "$D/policy"
    printf '# /etc/theme.conf\nscheme=day\nmode=%s\naccent=\nshape=classic\n' "$MODE" > "$D/theme.conf"
    {
        printf 'mkdir /users/tester\norientbus serve 0 &\nsleep -m 300\nstored serve 0 &\nsleep 1\n'
        printf 'setsess 1000\nstore &\necho ==S-WAIT==\n'
        # snapshots for the host while it clicks
        for _ in $(seq 1 45); do
            printf 'sleep 20\necho ==S-SNAP==\nopk list\ncat /data/tally/kv/firn.svc.tally.counters\n'
        done
    } > "$D/window.sh"
    local -a extra=("/bin/wasmhost=$WASMHOST" "/bin/fetch=$D/bin/fetch.elf" "/bin/setsess=$D/setsess"
        /etc/actions.d/ /etc/orientbus/ /etc/ssl/ /usr/ /usr/share/ /usr/share/locale/ /usr/share/locale/de/
        /usr/share/locale/en/ "/usr/share/locale/de/messages=locale/de/messages"
        "/usr/share/locale/en/messages=locale/en/messages" "/lib/mono.ttf=assets/osum-mono.ttf"
        "/etc/passwd=$D/passwd" "/etc/group=$D/group" "/etc/actions.d/store.actions=etc/actions.d/store.actions"
        "/etc/orientbus/policy=$D/policy" "/etc/store.conf=$D/store.conf" "/etc/ota.conf=$D/ota.conf"
        "/etc/ssl/roots.pem=$D/certs/ca.pem" "/etc/uitrace=$D/locale.conf" "/etc/theme.conf=$D/theme.conf"
        "/t/window.sh=$D/window.sh")
    local p
    for p in $WINDOW_PROGS; do extra+=("/bin/$p=$D/bin/$p.elf"); done
    for p in icons bold; do [ -f "assets/osum-$p.ttf" ] && extra+=("/lib/$p.ttf=assets/osum-$p.ttf"); done
    [ -f assets/osum-sans-bold.ttf ] && extra+=("/lib/bold.ttf=assets/osum-sans-bold.ttf")
    image "$D/window.img" "${extra[@]}"
}

window_boot() {
    timeout 2200 $QEMU_X86 $([ "$OSUM_QEMU_ACCEL" = kvm ] && echo "-cpu host" || echo "-cpu max") -smp 2 \
        -kernel "$D/k.img" -m 1024 \
        -append "gfx disp fbres=$RES wm wmdauer wmshell osum vfs bus nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 script=sh /t/window.sh;exit" \
        -serial "file:$D/w.txt" -display none -no-reboot -device "VGA,edid=on,xres=${RES%x*},yres=${RES#*x},vgamem_mb=32" \
        -monitor "unix:$SOCK,server,nowait" -netdev user,id=n0 -device e1000,netdev=n0,mac=52:54:00:0a:0b:0c \
        -drive "file=$D/window.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/qemuw.txt" 2>&1 &
    QPID=$!
}

# waits for one snapshot taken after now, so it shows the state after the last click
next_snapshot() {
    local n i=0; n=$(wclean | grep -ac '==S-SNAP==')
    while [ $i -lt 90 ] && [ "$(wclean | grep -ac '==S-SNAP==')" -lt $((n + 2)) ]; do sleep 1; i=$((i + 1)); done
    wclean | awk -v n=$((n + 1)) '/==S-SNAP==/{c++; next} c==n' > "$D/snapshot.txt"
}

install_and_open() {
    waitfor "==S-WAIT==" 200 || { bad "the guest did not reach the window part"; return 1; }
    MARK=1
    waitt "Tally" 120 && ok "the Store lists Tally from the signed source" || { bad "no Tally in the Store"; return 1; }
    shot s1-list
    tapt "Tally"; sleep 2; shot s2-detail
    local dialogs; dialogs=$(dlgn)
    mark; tapt "Installieren" || { bad "no 'Installieren' button"; return 1; }
    sleep 1; key ret; dlgyes "$dialogs"
    waitlog "done installiert" 150 && ok "installed through the Store window" || { bad "install did not finish"; return 1; }
    # The text trace lags behind the pixels on a loaded host: wait for the label before clicking it.
    waitt "Öffnen" 90 || { bad "no 'Öffnen' button"; return 1; }
    shot s3-installed
    tapt "Öffnen"
    app_window_painted && ok "'Öffnen' opens a window" || bad "no window after 'Öffnen'"
}

app_window_painted() {
    local _
    for _ in $(seq 1 20); do
        sleep 3; shot s4-app
        differs s3-installed s4-app && return 0
    done
    return 1
}

# The app has to follow the system's dark mode. Its window fills the left edge of the screen, where the desktop is
# dark too, so a light app window is the one thing that can make this area bright.
app_is_dark() { python3 -c "
import sys
from PIL import Image, ImageStat
area = Image.open(sys.argv[1]).convert('L').crop((8, 40, 400, 600))
sys.exit(0 if ImageStat.Stat(area).mean[0] < 90 else 1)" "$TMPD/$1.ppm"; }

use_and_remove() {
    key tab; typetext runden; key ret; sleep 3; shot s5-counter
    app_is_dark s5-counter && ok "the app window follows dark mode" || bad "the app window is light in dark mode"
    next_snapshot
    grep -qa "runden" "$D/snapshot.txt" && ok "typed in the window: the counter is saved in /data/tally" \
        || bad "the counter was not saved"
    key alt-f4; sleep 3
    local dialogs; dialogs=$(dlgn)
    # The list row only offers 'Öffnen'; remove sits on the detail page (same keys as tools/store/run.sh).
    mark; key ctrl-f down ret
    waitt "Entfernen" 90 || { bad "no 'Entfernen' button"; return 1; }
    mark; tapt "Entfernen"
    sleep 1; key ret; dlgyes "$dialogs"
    waitlog "done entfernt" 150 && ok "removed through the Store window" || bad "remove did not finish"
    next_snapshot
    grep -qa "tally -> " "$D/snapshot.txt" && bad "opk list still has tally" || ok "opk list has no tally"
}

window_part() {
    echo "== 5. the Store window: install, open, use, remove (German, dark) =="
    window_programs
    window_source
    window_image
    window_boot
    . tools/store/winlib.sh
    install_and_open && use_and_remove
    kill "$QPID" "$SERVER_PID" 2>/dev/null; wait "$QPID" 2>/dev/null
    if [ -n "$SHOTS" ]; then cp "$D/w.txt" "$SHOTS/serial.txt" 2>/dev/null; fi
}
