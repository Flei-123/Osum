#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
ULD=kernel/user/user.ld
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
seg() { awk -v n="@@$2" '/^@@/{on=($0==n);next} on' "$1" | tr -d '\r'; }
has() { seg "$1" "$2" | grep -qaE -- "$3" && ok "$4" || bad "$4 -- '$3' missing in @@$2"; }
hasnot() { seg "$1" "$2" | grep -qaE -- "$3" && bad "$4 -- '$3' present in @@$2" || ok "$4"; }

[ -x "$FIRNC" ] || { echo "firnc missing: $FIRNC"; exit 1; }
command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "LXAPP: skipped, qemu-system-x86_64 missing"; exit 0; }
ACCEL=""
[ -r /dev/kvm ] && [ -w /dev/kvm ] && ACCEL="-accel kvm -cpu host"

echo "== 1. build =="
bash tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/b0.txt" 2>&1 && ok "kernel builds" || { bad "kernel build failed"; head -12 "$TMPD/b0.txt"; }
[ -f "$TMPD/k0.img" ] || { # A web app is the system's Firefox with a window and a profile of its own (webapp.fi).
has "$M" web 'webapp: started' "a web app starts from its bundle"
has "$M" web 'proc firefox +uid=1000' "its browser runs as the session user"
has "$M" web 'aboutwelcome.enabled", false' "its profile has the window's preferences"
has "$M" web '#nav-bar' "its window has no address bar"
has "$M" webtwice 'open here' "a second start does not open a second browser on the profile"
[ "$(seg "$M" webfx | grep -acE 'proc firefox ')" = 2 ] && ok "starting Firefox leaves the web app running" || bad "Firefox start and web app do not run side by side"
[ "$(seg "$M" webalone | grep -acE 'proc firefox ')" = 1 ] && ok "stopping Firefox leaves the web app running" || bad "stopping Firefox ended the web app, or did not stop"
has "$M" webalone 'last=https://www.onenote.com/notebooks' "the browser got the address of the bundle"
has "$M" webplain 'no https:// address' "a plain http address is refused"
echo "LXAPP: $pass passed, $((fail+1)) failed"; exit 1; }
SRC="$TMPD/src"
mkdir -p "$SRC"
cp -r kernel/user/. "$SRC/"; cp tools/xfx/*.fi "$SRC/"
as --64 -o "$TMPD/crt.o" kernel/user/crt.s 2>/dev/null || bad "crt.s does not assemble"
PROGS="sh echo cat sleep tar lxapp webapp xfx xfxt xfxstub"
for p in $PROGS; do
    "$FIRNC" "$SRC/$p.fi" -o "$TMPD/$p.o" >"$TMPD/e$p" 2>&1 || { bad "firnc fails on $p.fi"; head -6 "$TMPD/e$p"; continue; }
    ld -T "$ULD" --defsym=USER_ENTRY="_F0.u_start" -o "$TMPD/$p.elf" "$TMPD/crt.o" "$TMPD/$p.o" 2>/dev/null || { bad "ld fails on $p"; continue; }
    strip --strip-all "$TMPD/$p.elf"
done
[ -f "$TMPD/lxapp.elf" ] && [ -f "$TMPD/xfxstub.elf" ] && ok "programs built: $PROGS" || bad "programs missing"
undef=$(nm -u "$TMPD/lxapp.elf" 2>/dev/null | awk '{print $NF}' | sed '/^$/d')
[ -z "$undef" ] && ok "lxapp has no undefined symbols" || bad "lxapp undefined: $undef"

echo "== 2. images =="
python3 -I tools/lxapp/mkfixtures.py "$TMPD" || bad "fixture generation failed"
[ -f "$TMPD/stubapp.manifest" ] && ok "fixtures written" || bad "fixtures missing"

cat > "$TMPD/main.sh" <<'SCRIPT'
echo @@usage
/bin/lxapp
echo rc=$?
/bin/lxapp nosuch status
echo rc=$?
/bin/lxapp stubapp bogus
echo rc=$?
echo @@fresh
/bin/lxapp stubapp status
/bin/lxapp stubapp start
echo rc=$?
echo @@install
/bin/lxapp stubapp install
/bin/xfxt waitfor /run/lx-stubapp.install done 120
/bin/lxapp stubapp status
/bin/xfxt exists /usr/bin/stubapp
/bin/xfxt exists /usr/share/lx/stubapp.tar
/bin/xfxt exists /usr/share/lx/stubapp.tar.part000
/bin/xfxt exists /usr/share/lx/stubapp.tar.part001
echo @@noruntime
/bin/xfxt sess 1000
/bin/lxapp stubapp start
echo rc=$?
/bin/lxapp linuxrt install
/bin/xfxt waitfor /run/lx-linuxrt.install done 120
/bin/lxapp linuxrt status
/bin/lxapp linuxrt start
echo rc=$?
echo @@start
/bin/xfxt zone 60 1
/bin/echo zone=Vienna > /etc/time.conf
/bin/lxapp stubapp start
echo rc=$?
/bin/lxapp stubapp status
/bin/xfxt procs
/bin/xfxt exists /run/xfx-1000/lx-stubapp.app
echo @@twice
/bin/lxapp stubapp start
echo rc=$?
echo @@stop
/bin/lxapp stubapp stop
echo rc=$?
/bin/lxapp stubapp status
/bin/xfxt procs
echo @@restart
/bin/lxapp stubapp start
echo rc=$?
/bin/lxapp stubapp stop
echo @@bad
/bin/lxapp badapp install
/bin/xfxt waitfor /run/lx-badapp.install failed 120
/bin/lxapp badapp status
/bin/xfxt exists /usr/bin/badapp
/bin/xfxt exists /usr/share/lx/badapp.installed
/bin/lxapp badapp start
echo rc=$?
echo @@one
/bin/lxapp stubapp start
/bin/xfxt procs
/bin/lxapp otherapp install
/bin/xfxt waitfor /run/lx-otherapp.install done 120
echo @@two
/bin/lxapp otherapp start
echo rc=$?
/bin/xfx start
echo rc=$?
/bin/xfxt procs
echo @@closed
/bin/xfx stop
/bin/lxapp otherapp stop
/bin/xfxt procs
echo @@web
/apps/onenote.osp/start
echo rc=$?
/bin/xfxt procs
cat /home/tester/.webapps/onenote/user.js
cat /home/tester/.webapps/onenote/chrome/userChrome.css
echo @@webtwice
/apps/onenote.osp/start
echo rc=$?
echo @@webfx
/bin/xfx start
echo rc=$?
/bin/xfxt procs
echo @@webalone
/bin/xfx stop
/bin/xfxt procs
cat /run/xfx-1000/web-onenote.log
echo @@webplain
/apps/plain.osp/start
echo rc=$?
echo @@stale
/bin/echo 99999 1000 > /run/xfx-1000/wayd.pid
/bin/lxapp otherapp start
echo rc=$?
cat /run/xfx-1000/wayd.pid
echo
echo @@log
cat /var/log/wayd.log
echo @@applog
cat /run/xfx-1000/lx-stubapp.log
echo @@xfxlog
cat /var/log/xfx.log
echo @@end
SCRIPT

DIRS="/bin/ /etc/ /run/ /tmp/ /t/ /var/ /var/log/ /usr/ /usr/bin/ /usr/share/ /usr/share/lx/ /lib/ /usr/lib/ /usr/lib/firefox/ /usr/share/xfx/ /apps/ /apps/stubapp.osp/ /apps/otherapp.osp/ /apps/linuxrt.osp/ /apps/badapp.osp/ /apps/onenote.osp/ /apps/plain.osp/ /home/@755:0:0 /home/tester/@700:1000:1000"
BASE=""
for p in sh echo cat sleep tar lxapp webapp xfx xfxt; do BASE="$BASE /bin/$p=$TMPD/$p.elf"; done
BASE="$BASE /bin/wayd=$TMPD/xfxstub.elf /etc/passwd=$TMPD/passwd@644:0:0 /etc/group=$TMPD/group@644:0:0"
BASE="$BASE /usr/lib/firefox/firefox=$TMPD/xfxstub.elf /usr/share/xfx/installed=$TMPD/xfx.installed@644:0:0 /usr/share/xfx/user.js=$TMPD/user.js@644:0:0"
PKG=""
for app in stubapp otherapp linuxrt badapp; do
    PKG="$PKG /apps/$app.osp/lx.app=$TMPD/$app.lx.app@644:0:0 /apps/$app.osp/lx.manifest=$TMPD/$app.manifest@644:0:0"
    for part in "$TMPD"/$app.part*; do PKG="$PKG /usr/share/lx/$app.tar.${part##*.}=$part@644:0:0"; done
done
printf '#!/bin/webapp\n' > "$TMPD/web.start"
awk -F"\t" '$1 == "onenote" { print "url=" $7 }' tools/webapps/apps.tsv > "$TMPD/onenote.web.app"
printf 'url=http://example.org/\n' > "$TMPD/plain.web.app"
for app in onenote plain; do PKG="$PKG /apps/$app.osp/start=$TMPD/web.start@755:0:0 /apps/$app.osp/web.app=$TMPD/$app.web.app@644:0:0"; done
bash tools/mkfsfi/mkfs.sh build "$TMPD/main.img" 16384 $DIRS $BASE $PKG "/t/run.sh=$TMPD/main.sh@644:0:0" > "$TMPD/mkfs.txt" 2>&1 && ok "image built" || { bad "mkfs failed"; head -5 "$TMPD/mkfs.txt"; }

echo "== 3. run =="
timeout 400 qemu-system-x86_64 $ACCEL -kernel "$TMPD/k0.img" -m 512 -append "osum nokbd nosched noproc nofs noring3 vfs script=sh /t/run.sh" \
    -serial "file:$TMPD/main.txt" -display none -no-reboot -drive "file=$TMPD/main.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
M="$TMPD/main.txt"
[ -n "${LXAPP_KEEP:-}" ] && cp "$M" "$LXAPP_KEEP/lxapp-serial.txt"
grep -qa '^@@end' "$M" && ok "script ran to the end" || bad "script did not finish"
has "$M" usage 'usage: lxapp <name>' "no argument prints usage"
has "$M" usage '^rc=2' "usage returns 2"
has "$M" usage 'lx: no lx.app for package' "unknown package is named"
has "$M" fresh 'installed=no install=idle state=stopped' "fresh status"
has "$M" fresh 'not installed' "start refuses without installation"
has "$M" install 'install started' "install returns at once"
has "$M" install 'waitfor=ok' "install reaches done"
has "$M" install 'installed=yes install=done state=stopped' "status after install"
[ "$(seg "$M" install | grep -ac 'exists=yes')" = 1 ] && ok "binary extracted, tar and parts removed" || bad "wrong set of files after install"
has "$M" noruntime 'no desktop session|runtime not installed' "start refused before the runtime exists"
hasnot "$M" noruntime 'lx: started' "app does not start without the runtime"
has "$M" noruntime 'installed=yes install=done' "runtime installs like an app"
has "$M" noruntime 'a runtime has no window' "a runtime cannot be started"
has "$M" start 'lx: started uid=1000' "start reports uid 1000"
has "$M" start 'installed=yes install=done state=running pid=[0-9]+' "status running"
has "$M" start 'proc stubapp +uid=1000' "app runs as the session user"
has "$M" start 'proc wayd +uid=1000' "wayd runs as the session user"
hasnot "$M" start 'proc (stubapp|wayd) +uid=0' "nothing runs as root"
has "$M" start 'exists=yes' "pid file written"
has "$M" twice 'already running' "second start refused"
has "$M" stop 'lx: stopped' "stop reports stopped"
has "$M" stop 'state=stopped' "status after stop"
hasnot "$M" stop 'proc stubapp ' "app gone after stop"
has "$M" stop 'proc wayd ' "the session display server stays after an app stops"
has "$M" restart 'lx: started uid=1000' "restart works"
has "$M" bad 'waitfor=ok' "tampered package ends in failed"
has "$M" bad 'installed=no install=failed' "failed status"
[ "$(seg "$M" bad | grep -ac 'exists=no')" = 2 ] && ok "tampered package extracted nothing" || bad "tampered package left files"
has "$M" bad 'not installed' "tampered package cannot start"
# Starting or closing one Linux app must not take the display away from another (LibreOffice died with Firefox's start).
wayd_of() { seg "$M" "$1" | sed -n 's/.*proc wayd  *uid=1000 pid=\([0-9]*\).*/\1/p'; }
first=$(wayd_of one)
[ -n "$first" ] && [ "$(wayd_of two)" = "$first" ] && ok "two more apps (lx and Firefox) use the running wayd" || bad "wayd changed: '$first' -> '$(wayd_of two | tr '\n' ' ')'"
has "$M" two 'xfx: started uid=1000' "Firefox starts next to Linux apps"
has "$M" two 'proc stubapp ' "the first app survives the later starts"
has "$M" two 'proc otherapp ' "the second app runs"
[ -n "$first" ] && [ "$(wayd_of closed)" = "$first" ] && ok "closing apps leaves the server running" || bad "closing an app ended or replaced wayd"
has "$M" closed 'proc stubapp ' "closing other apps leaves the first one running"
hasnot "$M" closed 'proc (firefox|otherapp) ' "the closed apps are gone"
has "$M" stale 'lx: started' "a stale server record does not block a start"
hasnot "$M" stale '^99999 ' "a stale server record is replaced"
has "$M" log 'xfxstub: wayd uid=1000' "wayd logs to its own file"
# One way to the display: only waydsession.fi may start or end the server.
strays=$(grep -lE '"(/bin/)?wayd\\0"' kernel/user/*.fi | grep -vx 'kernel/user/waydsession.fi')
[ -z "$strays" ] && ok "no launcher handles wayd on its own" || bad "wayd handled outside waydsession.fi: $strays"
has "$M" applog 'xfxstub: stubapp uid=1000 home=/home/tester xdg=/run/xfx-1000 args=3' "app got argv from lx.app and the session env"
has "$M" applog 'xfxstub: stubapp .* tz=Europe/Vienna' "the app knows the time zone of the desktop"
has "$M" xfxlog 'xfxstub: /usr/lib/firefox/firefox .* tz=Europe/Vienna' "Firefox knows the time zone of the desktop"
# A web app is the system's Firefox with a window and a profile of its own (webapp.fi).
has "$M" web 'webapp: started' "a web app starts from its bundle"
has "$M" web 'proc firefox +uid=1000' "its browser runs as the session user"
has "$M" web 'aboutwelcome.enabled", false' "its profile has the window's preferences"
has "$M" web '#nav-bar' "its window has no address bar"
has "$M" webtwice 'open here' "a second start does not open a second browser on the profile"
[ "$(seg "$M" webfx | grep -acE 'proc firefox ')" = 2 ] && ok "starting Firefox leaves the web app running" || bad "Firefox start and web app do not run side by side"
[ "$(seg "$M" webalone | grep -acE 'proc firefox ')" = 1 ] && ok "stopping Firefox leaves the web app running" || bad "stopping Firefox ended the web app, or did not stop"
has "$M" webalone 'last=https://www.onenote.com/notebooks' "the browser got the address of the bundle"
has "$M" webplain 'no https:// address' "a plain http address is refused"
echo "LXAPP: $pass passed, $fail failed"
[ "$fail" = 0 ]
