#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
TMPD=${1:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${1:-}" "$TMPD"
mkdir -p "$TMPD/bin"
PROGS="sh echo sleep elevate ls cat id wmd"
WMD=${WMD:-1}
SCALE=${SCALE:-1}
KSRC=$ROOT
. tools/lib/firnenv.sh
. tools/lib/oldtree.sh
echo "== 1. build =="
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 && ok "programs build" \
    || { bad "programs do not build"; tail -8 "$TMPD/b.txt"; echo "ELEVATE: $pass passed, $fail failed"; exit 1; }
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none \
    -o "$TMPD/bin/sessctl" tools/foreign/start.s tools/foreign/osum_main.c tools/elevate/sessctl.c 2> "$TMPD/cc.txt" \
    && ok "sessctl builds" || { bad "sessctl does not build"; head -5 "$TMPD/cc.txt"; echo "ELEVATE: $pass passed, $fail failed"; exit 1; }
if [ -n "${KERNEL_REF:-}" ]; then
    KSRC="$TMPD/kref"; mkdir -p "$KSRC"
    old_tree "$KERNEL_REF" "$KSRC"
    firnenv_prepare_old_tree "$KSRC"
fi
(cd "$KSRC" && ./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0) > "$TMPD/k.txt" 2>&1 && ok "kernel builds" \
    || { bad "kernel does not build"; tail -5 "$TMPD/k.txt"; echo "ELEVATE: $pass passed, $fail failed"; exit 1; }

printf 'lang=en\n' > "$TMPD/locale.conf"
printf 'root:x:0:0:root:/:/bin/sh\n' > "$TMPD/passwd"
cat > "$TMPD/g.sh" <<'EOS'
sleep 6
sessctl owner 1000
echo ==R1==
elevate /bin/echo ROOTRAN
echo ==R1END==
echo ==N1==
sessctl run 1000 /tmp/elevate
sessctl run 1000 /bin/id
echo ==N1END==
echo ==U1==
sessctl run 1000 /bin/elevate /bin/echo USERRAN1
echo ==U1END==
echo ==U2==
sessctl run 1000 /bin/sh /t/u2.sh
echo ==U2END==
echo ==U3==
sessctl run 1000 /bin/elevate /bin/echo USERRAN3
echo ==FERTIG==
EOS
printf 'elevate /bin/echo USERRAN2\n' > "$TMPD/u2.sh"
A=(build "$TMPD/disk.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf"
   /bin/ /t/ /tmp/ /var/ /var/log/ /etc/ "/etc/passwd=$TMPD/passwd" "/etc/locale.conf=$TMPD/locale.conf"
   /usr/ /usr/share/ /usr/share/locale/ /usr/share/locale/en/ "/usr/share/locale/en/messages=locale/en/messages"
   "/t/g.sh=$TMPD/g.sh" "/t/u2.sh=$TMPD/u2.sh" "/bin/sessctl=$TMPD/bin/sessctl" "/tmp/elevate=$TMPD/bin/id.elf")
[ -f assets/osum-icons.ttf ] && A+=("/lib/icons.ttf=assets/osum-icons.ttf")
for p in $PROGS; do A+=("/bin/$p=$TMPD/bin/$p.elf"); done
bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 && ok "disk built" \
    || { bad "mkfs"; tail -3 "$TMPD/mkfs.txt"; echo "ELEVATE: $pass passed, $fail failed"; exit 1; }

echo "== 2. boot (wmd=$WMD) =="
SOCK="$TMPD/mon.sock"; rm -f "$SOCK"
ACC=(); [ -w /dev/kvm ] && ACC=(-accel kvm -cpu host)
WMDWORDS=""; [ "$WMD" = 1 ] && WMDWORDS="wig wigapp=/bin/wmd wighalt=150"
timeout 520 qemu-system-x86_64 "${ACC[@]}" -kernel "$TMPD/k0.img" -m 512 \
    -append "gfx disp wm $WMDWORDS wmdauer wmshell osum vfs bus uiscale=$SCALE script=sh /t/g.sh;exit" \
    -serial "file:$TMPD/ser.txt" -display none -no-reboot -vga std \
    -monitor "unix:$SOCK,server,nowait" \
    -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$TMPD/qemu.txt" 2>&1 &
QPID=$!
waitfor() { local i=0; while [ $i -lt $(( $2 * 5 )) ]; do
        grep -qaF -- "$1" "$TMPD/ser.txt" 2>/dev/null && return 0
        kill -0 "$QPID" 2>/dev/null || return 1; sleep 0.2; i=$((i + 1)); done; return 1; }
nup() { local c; c=$(grep -ac 'wm: trusted dialog up no=' "$TMPD/ser.txt" 2>/dev/null); echo "${c:-0}"; }
waitn() { local i=0; while [ $i -lt $(( $1 * 5 )) ]; do [ "$(nup)" -ge "$2" ] && return 0; sleep 0.2; i=$((i + 1)); done; return 1; }
shot() { python3 tools/gfx/screenshot.py "$SOCK" "$1" 5 > /dev/null 2>&1; }
key() { echo "sendkey $1" > "$TMPD/kk.txt"; python3 tools/wm/monitor.py "$SOCK" "$TMPD/kk.txt" > /dev/null 2>&1; sleep 0.7; }

waitfor "wmd: ready" 90 || waitfor "wm: console" 30
sleep 2; shot "$TMPD/pre.ppm"
if waitn 60 1; then
    sleep 1.5; shot "$TMPD/r-up.ppm"
    key tab; key ret
fi
waitfor "==U1==" 60
if waitn 30 2; then
    sleep 1.5; shot "$TMPD/u1-up.ppm"
    key tab; key ret
fi
waitfor "==U2==" 200
if waitn 30 3; then
    sleep 1.5; shot "$TMPD/u2-up.ppm"
    key tab; key ret
fi
waitfor "==U3==" 200
if waitn 30 4; then
    sleep 1.5; shot "$TMPD/u3-up.ppm"
    key ret
fi
waitfor "==FERTIG==" 200 || echo "        no FERTIG before the time limit"
sleep 2
printf 'quit\n' | socat -t10 - "UNIX-CONNECT:$SOCK" >/dev/null 2>&1
wait "$QPID" 2>/dev/null
tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" > "$TMPD/ser.klar"; G="$TMPD/ser.klar"
for q in "$TMPD"/*.ppm; do [ -s "$q" ] && python3 -c "from PIL import Image; Image.open('$q').save('${q%.ppm}.png')" 2>/dev/null; done
grep -a "elevate:\|execas:\|trusted dialog up\|trusted dialog answer\|exec: trusted\|sessctl\|RAN\|uid=" "$G" | head -40 | sed 's/^/        /'

echo "== 3. checks =="
part() { awk -v a="==$1==" -v b="==$2==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$G"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
part R1 R1END > "$TMPD/p-r1.txt"; part N1 N1END > "$TMPD/p-n1.txt"; part U1 U1END > "$TMPD/p-u1.txt"; part U2 U2END > "$TMPD/p-u2.txt"; part U3 FERTIG > "$TMPD/p-u3.txt"
has "$TMPD/p-r1.txt" "ROOTRAN" "root: Yes in the dialog starts the target"
has "$TMPD/p-n1.txt" "uid=1000" "a user copy of a program at another path stays uid 1000"
grep -qa "exec: trusted root start of /tmp/elevate" "$G" && bad "a copy at /tmp/elevate was started as root" || ok "no root start for /tmp/elevate"
grep -qa "exec: trusted root start of /bin/id" "$G" && bad "/bin/id was started as root" || ok "no root start for /bin/id"
has "$TMPD/p-u1.txt" "exec: trusted root start of /bin/elevate" "user execve of /bin/elevate starts it as root"
has "$TMPD/p-u1.txt" "USERRAN1" "user execve: Yes in the dialog starts the target"
has "$TMPD/p-u2.txt" "exec: trusted root start of /bin/elevate" "user shell spawn of elevate starts it as root"
has "$TMPD/p-u2.txt" "USERRAN2" "user shell spawn: Yes in the dialog starts the target"
has "$TMPD/p-u3.txt" "elevate: denied" "user: No in the dialog denies"
grep -qa "USERRAN3" "$G" && bad "the denied target was started" || ok "the denied target did not run"
N=$(grep -ac 'wm: trusted dialog up no=' "$G"); [ "$N" -ge 4 ] && ok "dialog shown $N times (root, user execve, user shell, user No)" || bad "dialog shown $N times, want 4"
A=$(grep -ac 'wm: trusted dialog answer=1' "$G"); [ "$A" -ge 3 ] && ok "three Yes answers" || bad "Yes answers: $A"
grep -qa "elevate: no dialog" "$G" && bad "elevate reported no dialog" || ok "no 'no dialog' report"
L=$(grep -a 'wm: trusted dialog layout' "$G" | tail -1)
if [ -n "$L" ] && [ -s "$TMPD/pre.png" ] && [ -s "$TMPD/u1-up.png" ]; then
    python3 -I tools/elevate/visible.py "$TMPD/pre.png" "$TMPD/u1-up.png" "$L" > "$TMPD/vis.txt" 2>&1
    sed 's/^/        /' "$TMPD/vis.txt"
    grep -q '^VISIBLE-OK' "$TMPD/vis.txt" && ok "the user-session dialog is visible on screen (wmd=$WMD)" || bad "the dialog is not visible on screen"
else bad "no layout line or no screenshots for the visibility check"; fi
echo "ELEVATE: $pass passed, $fail failed"
[ "$fail" = 0 ]
