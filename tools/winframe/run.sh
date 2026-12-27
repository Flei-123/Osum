#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/winframe/run.sh [<work dir>] -- every window has exactly one title bar, decided by the Wayland protocol.
#   /root/jarvis/bin/heavy bash tools/winframe/run.sh
# Six clients (tools/winframe/wldeco.c) negotiate in different ways; the screenshot is counted by barcount.py.
# Counter-proof: the same run with a wayd that ignores set_mode (the old behaviour) must show two bars.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
. tools/lib/summary.sh
summary_begin WINFRAME
export FIRNLIB="$ROOT/lib"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { summary_emit "$pass" "$fail"; exit; }

D=${1:-$(mktemp -d)}
mkdir -p "$D/bin" "$D/mutant-bin" "$D/gen"
QPID=""
trap 'summary_guard; [ -n "$QPID" ] && kill "$QPID" 2>/dev/null; [ -n "${WINFRAME_KEEP:-}" ] || rm -rf "$D"' EXIT
WLB=${WLBUILD:-/root/wl-build}
PROGS="sh sleep echo cat ls wayd"
# case:window colour; a client's position follows its connection order, so start them one by one
CASES="none:c02020 xdg-client:20c020 xdg-default:2020c0 kde-client:c0c020 kde-default:20c0c0 xdg-switch:c020c0"

build_client() {
    local x=/usr/share/wayland-protocols/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml pr b
    for pr in "$x" assets/wayland/server-decoration.xml; do
        b=$(basename "$pr" .xml)
        wayland-scanner client-header "$pr" "$D/gen/$b-client-protocol.h" && wayland-scanner private-code "$pr" "$D/gen/$b-protocol.c" || return 1
    done
    musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -D_GNU_SOURCE \
        -I"$WLB/musl-root/include" -I"$WLB/wayland-1.21.0/gen" -I"$D/gen" -o "$D/wldeco" \
        tools/foreign/start.s tools/foreign/osum_main.c tools/winframe/wldeco.c "$WLB/wayland-1.21.0/gen/xdg-shell-protocol.c" \
        "$D/gen/xdg-decoration-unstable-v1-protocol.c" "$D/gen/server-decoration-protocol.c" -L"$WLB/musl-root/lib" -lwayland-client -lffi
}

build_mutant_wayd() {
    mkdir -p "$D/mutant" && cp -a kernel lib tools vendor assets firn.toolchain "$D/mutant/" 2>/dev/null
    sed -i 's/send_xdg_mode(c, id, mode)$/send_xdg_mode(c, id, XDG_MODE_SERVER_SIDE)/' "$D/mutant/kernel/user/wayd/wd_deco.fi"
    grep -q 'send_xdg_mode(c, id, XDG_MODE_SERVER_SIDE)' "$D/mutant/kernel/user/wayd/wd_deco.fi" || return 1
    (cd "$D/mutant" && FIRNLIB="$D/mutant/lib" bash tools/sync/build.sh "$D/mutant-bin" 0 wayd)
}

# boot <wayd.elf> <name>: runs all cases and leaves <name>.ppm and <name>.txt
boot() {
    local wayd=$1 name=$2 entry
    {
        echo "wayd /tmp/wayland-0 2000000000 0 &"
        echo "sleep 2"
        for entry in $CASES; do echo "wldeco /tmp/wayland-0 ${entry%:*} ${entry#*:} &"; echo "sleep 2"; done
        echo "sleep 6"; echo "echo ==SHOWN=="; echo "sleep 600"
    } > "$D/g.sh"
    local a=(build "$D/$name.img" 32768 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/
             /var/ /var/log/ /etc/ /usr/ /usr/share/ /usr/share/wayd/ "/bin/wldeco=$D/wldeco" "/t/g.sh=$D/g.sh") p
    for p in $PROGS; do
        if [ "$p" = wayd ]; then a+=("/bin/wayd=$wayd"); else a+=("/bin/$p=$D/bin/$p.elf"); fi
    done
    bash tools/mkfsfi/mkfs.sh "${a[@]}" > "$D/$name.mkfs" 2>&1 || { tail -3 "$D/$name.mkfs"; return 1; }
    local sock="$D/$name.sock" acc=() i=0
    [ -w /dev/kvm ] && acc=(-accel kvm -cpu host)
    timeout 600 qemu-system-x86_64 "${acc[@]}" -kernel "$D/k0.img" -m 768 \
        -append "gfx disp wm wmdauer wmshell osum vfs bus script=sh /t/g.sh;exit" -serial "file:$D/$name.ser" \
        -display none -no-reboot -vga std -monitor "unix:$sock,server,nowait" \
        -drive "file=$D/$name.img,format=raw,if=ide,index=0" > "$D/$name.qemu" 2>&1 &
    QPID=$!
    while [ "$i" -lt 600 ] && kill -0 "$QPID" 2>/dev/null && ! grep -qaF "==SHOWN==" "$D/$name.ser" 2>/dev/null; do
        sleep 0.5; i=$((i + 1))
    done
    printf 'screendump %s\n' "$D/$name.ppm" | timeout 20 socat -t10 - "UNIX-CONNECT:$sock" > /dev/null 2>&1
    sleep 3
    kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null; QPID=""
    tr -cd '\11\12\15\40-\176' < "$D/$name.ser" | grep -ao 'wldeco [a-z-]* [a-z-]*=[0-9]*' > "$D/$name.txt"
    local colours=""
    for entry in $CASES; do colours="$colours ${entry#*:}"; done
    # shellcheck disable=SC2086
    python3 -I tools/winframe/barcount.py "$D/$name.ppm" $colours >> "$D/$name.txt"
}

says() { if grep -qxF -- "$2" "$D/$1.txt"; then ok "$3"; else bad "$3 -- '$2' missing"; fi; }

echo "== 1. build =="
build_client > "$D/cc.txt" 2>&1 || { bad "wldeco does not build (needs $WLB)"; tail -5 "$D/cc.txt"; finish; }
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/b.txt" 2>&1 || { bad "programs do not build"; tail -10 "$D/b.txt"; finish; }
./tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/k.txt" 2>&1 || { bad "kernel does not build"; tail -5 "$D/k.txt"; finish; }
build_mutant_wayd > "$D/mutant.txt" 2>&1 || { bad "mutant wayd does not build"; tail -10 "$D/mutant.txt"; finish; }
ok "client, programs, kernel and mutant wayd build"

echo "== 2. one title bar per window =="
boot "$D/bin/wayd.elf" real || { bad "boot failed"; finish; }
sed 's/^/        /' "$D/real.txt"
says real "c02020 bars=1 strip=1 frame=0" "no negotiation: the client's own bar only"
says real "20c020 bars=1 strip=1 frame=0" "xdg-decoration set_mode(client), as VSCodium: own bar only"
says real "2020c0 bars=1 strip=0 frame=1" "xdg-decoration without set_mode: server bar"
says real "c0c020 bars=1 strip=1 frame=0" "KDE request_mode(client), as GTK3/Firefox: own bar only"
says real "20c0c0 bars=1 strip=0 frame=1" "KDE decoration without request: server bar"
says real "c020c0 bars=1 strip=1 frame=0" "switch from server to client side: the server bar is gone at the next commit"
says real "wldeco xdg-client xdg-mode=1" "set_mode(client) is answered client side"
[ "$(grep -c '^wldeco kde-client kde-mode=' "$D/real.txt")" = 2 ] && ok "KDE: initial mode plus one answer, the repeated request stays silent" \
    || bad "KDE: $(grep -c '^wldeco kde-client kde-mode=' "$D/real.txt") mode events, 2 expected"

echo "== 3. counter-proof: a wayd that ignores set_mode =="
boot "$D/mutant-bin/wayd.elf" mutant || { bad "mutant boot failed"; finish; }
says mutant "20c020 bars=2 strip=1 frame=1" "the mutant shows two bars on the VSCodium case"
finish
