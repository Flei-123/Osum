#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/welcome/run.sh -- E3: THE WELCOME WINDOW (/bin/welcome), MEASURED.
#
#   /root/jarvis/bin/heavy bash tools/welcome/run.sh
#
# Part A, guest shell (no display): the switch /etc/welcome.conf
#   - no file          -> `welcome status` says show=nein (a missing file means NO)
#   - `welcome show on`  -> the file holds show=ja, status says ja
#   - `welcome show off` -> the file holds show=nein, status says nein
#   - `welcome -a` with show=nein exits silently (rc 0, no window line)
#   - COUNTER-PROBE: `welcome -a` with show=ja TRIES to open the window
#     (no display in this guest -> "welcome: no surface"); so the silent exit above
#     is the switch and not a broken program
#   - bad arguments -> usage, rc 2
# Part B, audit machine with a display: /etc/welcome.conf (show=ja) in the image,
# the desktop starts `/bin/welcome -a` by itself: wizard page 0 (language) with its rects.
# Part C: every page opened by the conf key p= (0 language, 1 Wi-Fi with f=1 fake networks, 2 crash reports, 3 done) reports its
# page number and its controls; small window sizes keep the navigation inside the window.
# Part D: clicks walk the wizard (next, next, next, row opens Settings, finish).
# Static: the string keys exist in de + en, the bundle is in the stick list.
set -uo pipefail
cd "$(dirname "$0")/../.."
export VM_STOP=guest   # the checks read the disk image afterwards (tools/lib/vmstop.sh)
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there and should not be" || ok "$3"; }
part() { awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$1"; }
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
# ---- static
for l in de en; do
    miss=0
    for k in title show sett back next done lang.head lang.note lang.search lang.open net.head net.note net.noadapter net.empty net.open net.secured net.saved net.pw net.connect net.fail net.short net.retry done.head done.note step.upd step.disp crash.title crash.head crash.note crash.what crash.not crash.yes crash.no crash.on crash.off crash.wait crash.fail; do
        n=$(grep -c "^welcome\.$k = " locale/$l/messages)
        [ "$n" = 1 ] || { miss=$((miss+1)); echo "    key welcome.$k: $n entries in $l"; }
    done
    [ "$miss" = 0 ] && ok "locale $l: 27 wizard keys, each exactly once" || bad "locale $l: $miss wizard keys missing or duplicated"
done
grep -q 'privacy welcome[ "]' tools/usbimg/build.sh && ok "usbimg PROGS has welcome" || bad "usbimg PROGS"
grep -q '/apps/welcome.osp/start' tools/usbimg/build.sh && ok "usbimg PFLICHT has the bundle" || bad "usbimg PFLICHT"
grep -q 'welcome_start()' kernel/user/desktop.fi && ok "desktop starts the welcome window" || bad "desktop hook"
grep -q 'welcome.conf' kernel/user/instaccount.fi && ok "installer writes /etc/welcome.conf" || bad "installer hook"
# ---- part A
mkdir -p "$TMPD/bin"
PROGS="sh cat echo welcome"
if bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1; then ok "welcome builds"; else bad "build"; head -20 "$TMPD/b.txt"; echo "WELCOME: $pass passed, $fail failed"; exit 1; fi
if ./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1; then ok "kernel builds"; else bad "kernel"; tail -5 "$TMPD/k.txt"; echo "WELCOME: $pass passed, $fail failed"; exit 1; fi
cat > "$TMPD/s.sh" <<'EOS'
echo ==ST0==
welcome status
echo ==ON==
welcome show on
cat /etc/welcome.conf
welcome status
echo ==OFF==
welcome show off
cat /etc/welcome.conf
welcome status
echo ==AQUE==
welcome -a
echo ==AOFF==
echo crash=asked >> /etc/welcome.conf
welcome -a
echo rc=$?
echo ==AON==
welcome show on
welcome -a
echo ==USE==
welcome frob
echo ==END==
EOS
bash tools/mkfsfi/mkfs.sh build "$TMPD/d.img" 20000 /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$TMPD/bin/$p.elf"; done) \
    "/t/s.sh=$TMPD/s.sh" > "$TMPD/mkfs.txt" 2>&1 || tail -3 "$TMPD/mkfs.txt"
timeout 150 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 \
    -kernel "$TMPD/k0.img" -m 512 \
    -append "osum vfs nokbd script=sh /t/s.sh;exit" \
    -serial "file:$TMPD/o.txt" -display none -no-reboot \
    -drive "file=$TMPD/d.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$TMPD/o.txt" > "$TMPD/o.klar"
for s in "ST0 ON" "ON OFF" "OFF AQUE" "AQUE AOFF" "AOFF AON" "AON USE" "USE END"; do set -- $s; part "$TMPD/o.klar" "$1" "$2" > "$TMPD/$1.txt"; done
has "$TMPD/ST0.txt" "welcome: show=nein" "no file -> status nein"
has "$TMPD/ON.txt" "show=ja" "show on: the file holds show=ja"
has "$TMPD/ON.txt" "welcome: show=ja" "show on: status says ja"
has "$TMPD/OFF.txt" "show=nein" "show off: the file holds show=nein"
has "$TMPD/OFF.txt" "welcome: show=nein" "show off: status says nein"
has "$TMPD/AQUE.txt" "welcome: no surface" "-a with show=nein asks the open crash report question"
hasnot "$TMPD/AOFF.txt" "welcome: ready" "-a with show=nein and the question asked opens no window"
hasnot "$TMPD/AOFF.txt" "welcome: no surface" "-a with show=nein does not even try"
has "$TMPD/AOFF.txt" "rc=0" "-a with show=nein exits with 0"
has "$TMPD/AON.txt" "welcome: no surface" "COUNTER-PROBE: -a with show=ja tries to open the window"
has "$TMPD/USE.txt" "usage: welcome" "bad argument: usage text"
# ---- audit machine helper: run_audit <tag> <conf text> <book text> -> $W/<tag>/serial.txt
W=$(mktemp -d); trap 'rm -rf "$TMPD" "$W"' EXIT
run_audit() {
    local V="$W/$1"
    printf "$2" > "$V.conf"
    printf "%b\nmonitor quit\n" "$3" > "$V.book"
    AUDIT_DISK_BLOCKS=${AUDIT_DISK_BLOCKS:-114688} DESIGNBUILD="$W/build" AUDIT_MKFS_EXTRA="/etc/ /etc/welcome.conf=$V.conf" \
        bash tools/design/audit.sh "$V" accel=kvm uitrace=yes halt=300 \
        progs="desktop taskbar settings launcher explorer edit sh echo ls cat theme welcome" drehbuch="$V.book" > "$V.log" 2>&1
}
rects_of() { grep -a '^welcome: rect ' "$1" | wc -l; }
lay_num() { echo "$1" | sed -n "s/.* $2=\([0-9]*\).*/\1/p"; }
# ---- part B: the desktop starts the wizard by itself (page 0, language)
run_audit auto 'show=ja\n' 'warteauf "welcome: ready" || 240\nwarte 3\nfoto 00-lang\n'
S="$W/auto/serial.txt"
has "$S" "welcome: ready" "audit machine: the desktop started the welcome wizard by itself"
has "$S" "welcome: page 0 of 4" "wizard opens on page 0"
n=$(rects_of "$S")
[ "$n" -ge 4 ] && ok "page 0 reports $n controls (field, chevron, dots, next)" || bad "page 0 controls: $n"
c=$(grep -acE 'CRASH|EXCEPTION' "$S" 2>/dev/null; true)
[ "$c" = 0 ] && ok "no crash" || bad "crash lines: $c"
# ---- part C: each page opens directly (conf p=) and fits small windows
page_check() { # tag page extra-conf w h expected-min-rects
    run_audit "$1" "show=ja\np=$2\n$3w=$4\nh=$5\n" 'warteauf "welcome: ready" || 240\nwarte 3\nfoto 00\n'
    local SS="$W/$1/serial.txt"
    has "$SS" "welcome: page $2 of 4" "page $2 at $4x$5 opens"
    has "$SS" "welcome: geom x=160 y=120 w=$4 h=$5" "page $2 at $4x$5 has the asked size"
    local r; r=$(rects_of "$SS")
    [ "$r" -ge "$6" ] && ok "page $2 at $4x$5: $r controls (>= $6)" || bad "page $2 at $4x$5: $r controls (< $6)"
    local bottom; bottom=$(grep -a '^welcome: rect ' "$SS" | sed -n 's/.* y=\([0-9]*\) w=[0-9]* h=\([0-9]*\)$/\1 \2/p' | awk '{b=$1+$2; if(b>m)m=b} END{print m+0}')
    [ "$bottom" -le "$5" ] 2>/dev/null && ok "page $2 at $4x$5: all controls end inside the window ($bottom <= $5)" || bad "page $2 at $4x$5: controls end at $bottom > $5"
    local cc; cc=$(grep -acE 'CRASH|EXCEPTION' "$SS" 2>/dev/null; true)
    [ "$cc" = 0 ] && ok "page $2 at $4x$5: no crash" || bad "page $2 at $4x$5: crash lines $cc"
}
page_check pg0 0 '' 520 420 4
page_check pg1 1 'f=1\ns=1\n' 520 420 6
page_check pg2 2 '' 520 420 4
page_check pg2s 2 '' 360 360 4
page_check pg3 3 '' 520 420 4
page_check pg1s 1 'f=1\n' 360 360 5
# ---- part D: the clicks walk the wizard
run_audit walk 'show=ja\nf=1\ns=1\n' 'warteauf "welcome: ready" || 240
warte 3
klickauf wlnth7x2
warteauf "welcome: page 1 of 4" || 60
warte 2
fahre 1270,790
warte 1
foto 01-net
klickauf wlnth7x3
warteauf "welcome: page 2 of 4" || 60
warte 2
klickauf wlnth7x-1
warteauf "welcome: page 3 of 4" || 60
warte 2
fahre 1270,790
warte 1
foto 02-done
klickauf wlnth6x0
warteauf "settings: ready" || 120
warte 2
foto 03-settings
'
S="$W/walk/serial.txt"
has "$S" "welcome: page 1 of 4" "click next: Wi-Fi page"
has "$S" "welcome: page 2 of 4" "click next: crash report page"
has "$S" "welcome: page 3 of 4" "click next: done page"
has "$S" "settings: ready" "click on a done row opens Settings"
c=$(grep -acE 'CRASH|EXCEPTION' "$S" 2>/dev/null; true)
[ "$c" = 0 ] && ok "no crash after the clicks" || bad "crash lines after the clicks: $c"
# ---- part E: Finish and Close write show=nein; next boot skips welcome; K_SHOW opt-in keeps show=ja
# E1: Next past the crash report page, then Finish: writes show=nein and next boot with -a opens no window
run_audit fin 'show=ja\np=2\n' 'warteauf "welcome: ready" || 240
warte 2
klickauf wlnth7x-1
warteauf "welcome: page 3 of 4" || 60
warte 2
klickauf wlnth7x-1
warteauf "welcome: show=nein" || 60
warte 2
'
S="$W/fin/serial.txt"
has "$S" "welcome: show=nein" "Finish writes show=nein"
bash tools/mkfsfi/mkfs.sh cat "$W/fin/disk.img" /etc/welcome.conf > "$W/fin.persisted" 2>/dev/null
has "$W/fin.persisted" "show=nein" "Finish persisted show=nein to /etc/welcome.conf on disk"
PERSISTED=$(cat "$W/fin.persisted")
run_audit fin2 "${PERSISTED}\n" 'warteauf "taskbar: ready" || 240
warte 8
'
S2="$W/fin2/serial.txt"
has "$S2" "taskbar: ready" "next boot reached desktop"
hasnot "$S2" "welcome: ready" "next boot after Finish opens no welcome window"

# E2: closing the window with X writes show=nein
run_audit closex 'show=ja\n' 'warteauf "welcome: ready" || 240
warte 2
taste f12
warte 3
klickauf cap_close
warteauf "welcome: show=nein" || 60
warte 2
'
S="$W/closex/serial.txt"
has "$S" "welcome: show=nein" "window close (X) writes show=nein"
bash tools/mkfsfi/mkfs.sh cat "$W/closex/disk.img" /etc/welcome.conf > "$W/closex.persisted" 2>/dev/null
has "$W/closex.persisted" "show=nein" "window close (X) persisted show=nein to /etc/welcome.conf on disk"

# E3 (COUNTER-PROBE): explicitly checking "Show at startup" (K_SHOW) before Finish keeps show=ja
run_audit keep 'show=ja\np=3\n' 'warteauf "welcome: ready" || 240
warte 2
klickauf wlnth3x0
warteauf "welcome: show=ja" || 60
warte 1
klickauf wlnth7x-1
warte 3
'
S="$W/keep/serial.txt"
has "$S" "welcome: show=ja" "COUNTER-PROBE: checking K_SHOW enables startup launch"
hasnot "$S" "welcome: show=nein" "COUNTER-PROBE: Finish does not overwrite explicit K_SHOW opt-in"
bash tools/mkfsfi/mkfs.sh cat "$W/keep/disk.img" /etc/welcome.conf > "$W/keep.persisted" 2>/dev/null
has "$W/keep.persisted" "show=ja" "COUNTER-PROBE: /etc/welcome.conf stays show=ja when K_SHOW was checked"

echo "WELCOME: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
