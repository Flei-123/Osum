#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/webapps/shot.sh <workdir from prep-firefox.sh> <outdir> -- the OneNote web app with the real Firefox in QEMU
# (user-mode network), screenshots through the monitor in <outdir>/shot-*.png. A look, not a verdict: the pass/fail
# checks of /bin/webapp are in tools/lxapp/run.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
WD=${1:?workdir}
OUT=${2:?outdir}
mkdir -p "$OUT"
SOCK="$OUT/mon.sock"
mkdir -p "$OUT/src" && cp -r kernel/user/. tools/xfx/*.fi "$OUT/src/"
"$FIRNC" "$OUT/src/xfxt.fi" -o "$OUT/xfxt.o" || exit 1
as --64 -o "$OUT/crt.o" kernel/user/crt.s || exit 1
ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$OUT/xfxt.elf" "$OUT/crt.o" "$OUT/xfxt.o" || exit 1
printf '#!/bin/webapp\n' > "$OUT/start"
awk -F'\t' '$1 == "onenote" { print "url=" $7 }' tools/webapps/apps.tsv > "$OUT/web.app"
[ -z "${WEBAPP_URL:-}" ] || echo "url=$WEBAPP_URL" > "$OUT/web.app"
printf 'root:x:0:0:root:/root:/bin/sh\ntester:x:1000:1000:tester:/home/tester:/bin/sh\n' > "$OUT/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$OUT/group"
echo installed > "$OUT/installed"
(
    i=0
    until grep -qa 'WEBAPP-RC=' "$OUT/ser.txt" 2> /dev/null; do sleep 5; i=$((i + 5)); [ "$i" -gt 900 ] && exit 0; done
    for at in 60 150 260; do
        sleep $((at - ${last:-0})); last=$at
        [ "$at" = 260 ] && printf 'sendkey f5\n' | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1 && sleep 40
        printf 'screendump %s/shot-%s.ppm\n' "$OUT" "$at" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1
    done
    sleep 3; printf 'quit\n' | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1
) &
DP=$!
trap 'kill $DP 2>/dev/null' EXIT
EXTRA="/bin/xfxt=$OUT/xfxt.elf@755 /etc/passwd=$OUT/passwd@644 /etc/group=$OUT/group@644
 /usr/share/xfx/@755 /usr/share/xfx/installed=$OUT/installed@644 /usr/share/xfx/user.js=$PWD/assets/xfx/user.js@644
 /usr/share/xfx/userChrome.css=$PWD/assets/xfx/userChrome.css@644 /apps/@755 /apps/onenote.osp/@755
 /apps/onenote.osp/start=$OUT/start@755 /apps/onenote.osp/web.app=$OUT/web.app@644
 /run/@755 /var/@755 /var/log/@755 /home/@755:0:0 /home/tester/@700:1000:1000"
GUI=1 GUI_EXTRA="webapp taskbar chmod" DONE=FX-END BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-1500} MEM=${MEM:-3072} \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace nic nip=10.0.2.15/24 ngw=10.0.2.2 script=sh /etc/fx.sh;exit" \
    QEMU_EXTRA="-netdev user,id=n0 -device e1000,netdev=n0 -vga std" EXTRA="$(echo $EXTRA)" \
    bash tools/linuxapps/run.sh "$WD" tools/webapps/guest-shot.sh "$OUT"
for p in "$OUT"/shot-*.ppm; do python3 -I -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[1][:-3] + "png")' "$p"; done
ls "$OUT"/shot-*.png
