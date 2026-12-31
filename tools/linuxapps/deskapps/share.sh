#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `deskappshare`: LibreOffice started through the Linux-app launcher keeps running and keeps its display when a
# second Linux app is started and stopped. usage: DESKAPPS_WD=<dir from prep.sh> share.sh [outdir]
set -uo pipefail
cd "$(dirname "$0")/../../.."
. tools/lib/firnenv.sh
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
OUT=${1:-$T/out}
mkdir -p "$OUT"
OUT=$(realpath "$OUT")
WD=${DESKAPPS_WD:-$T/wd}
pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
die() { bad "$1"; tail -5 "$2" | sed 's/^/        /'; echo "DESKAPPSHARE: $pass ok, $fail fail"; exit 1; }

if [ ! -f "$WD/run/spec.txt" ]; then
    deb=$(python3 -I tools/linuxapps/lxstore/fetchapp.py gridcraft) || die "GridCraft download" /dev/null
    bash tools/linuxapps/deskapps/prep.sh "$WD" "$deb" > "$T/prep.log" 2>&1 || die "guest root" "$T/prep.log"
fi

SRC=$T/src
mkdir -p "$SRC"
cp -r kernel/user/. "$SRC/"
cp tools/xfx/xfxt.fi "$SRC/"
as --64 -o "$T/crt.o" kernel/user/crt.s
"$FIRNC" "$SRC/xfxt.fi" -o "$T/xfxt.o" > "$T/xfxt.log" 2>&1 \
    && ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$OUT/xfxt.elf" "$T/crt.o" "$T/xfxt.o" \
    && strip --strip-all "$OUT/xfxt.elf" || die "xfxt build" "$T/xfxt.log"

printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/home/tester:/bin/sh\n' > "$OUT/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$OUT/group"
: > "$OUT/marker"
printf 'exec=/usr/lib/libreoffice/program/oosplash --impress --norestore --nologo\nproc=oosplash\ncheck=/usr/lib/libreoffice/program/oosplash\nenv=SAL_USE_VCLPLUGIN=gtk3\nenv=GDK_BACKEND=wayland\n' > "$OUT/office.lx.app"
printf 'exec=/usr/bin/gridcraft\nproc=gridcraf\ncheck=/usr/bin/gridcraft\nenv=WINIT_UNIX_BACKEND=wayland\nenv=WGPU_BACKEND=gl\n' > "$OUT/sheet.lx.app"

cat > "$OUT/guest.sh" <<'SCRIPT'
/bin/xfxt sess 1000
echo SHARE-first
/bin/lxapp office start
sleep 90
/bin/xfxt procs
echo SHARE-second
/bin/lxapp sheet start
sleep 40
/bin/xfxt procs
echo SHARE-stopped
/bin/lxapp sheet stop
sleep 10
/bin/xfxt procs
echo SHARE-logs
cat /run/xfx-1000/lx-office.log
echo SHARE-server
cat /var/log/wayd.log
echo FX-END
SCRIPT

SPEC_IN=$OUT/spec.in
# Directories that get an owner or mode here must not stand in the spec twice.
grep -v -E '^(/etc/(passwd|group|shadow)=|(/home|/run|/tmp|/var|/var/log|/apps|/usr/share/lx)/@)' "$WD/run/spec.txt" > "$SPEC_IN"
EXTRA_SPEC="/bin/xfxt=$OUT/xfxt.elf@755 /etc/passwd=$OUT/passwd@644 /etc/group=$OUT/group@644 /home/@755:0:0 /home/tester/@700:1000:1000 /run/@755 /var/@755 /var/log/@755 /tmp/@1777 /apps/@755 /apps/office.osp/@755 /apps/sheet.osp/@755 /apps/office.osp/lx.app=$OUT/office.lx.app@644 /apps/sheet.osp/lx.app=$OUT/sheet.lx.app@644 /usr/share/lx/@755 /usr/share/lx/linuxrt.installed=$OUT/marker@644 /usr/share/lx/office.installed=$OUT/marker@644 /usr/share/lx/sheet.installed=$OUT/marker@644"
SPEC=$SPEC_IN GUI=1 GUI_EXTRA="lxapp" DONE=FX-END TMO=${TMO:-900} MEM=${MEM:-4096} SMP=${SMP:-4} INODES=${INODES:-80000} \
    EXTRA="$EXTRA_SPEC" KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace smpfrueh script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" "$OUT/guest.sh" "$OUT/run" > "$OUT/run.log" 2>&1

S=$OUT/run/ser.clean
[ -s "$S" ] || die "no serial output" "$OUT/run.log"
grep -qa '^FX-END' "$S" && ok "guest script finished" || bad "guest script did not finish"
# No grep -q behind it: with pipefail the early exit would fail a long section.
section() { awk -v from="$1" -v to="$2" '$0 == from { on = 1; next } $0 == to { on = 0 } on' "$S"; }
alive() { section "$1" "$2" | grep -aE "^xfxt: proc soffice\. +uid=1000" > /dev/null; }
alive SHARE-first SHARE-second && ok "LibreOffice runs" || bad "LibreOffice did not start"
alive SHARE-second SHARE-stopped && ok "LibreOffice survives the start of a second app" || bad "LibreOffice is gone after the second start"
alive SHARE-stopped SHARE-logs && ok "LibreOffice survives the stop of the second app" || bad "LibreOffice is gone after the second app stopped"
section SHARE-second SHARE-stopped | grep -aE "^xfxt: proc gridcraf +uid=1000" > /dev/null && ok "the second app runs" || bad "the second app did not start"
grep -qaE 'display: Broken pipe' "$S" && bad "an app lost its display" || ok "no app lost its display"
echo "DESKAPPSHARE: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
