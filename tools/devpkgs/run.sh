#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `devpkgs`: the developer packages are installed through the real store path, then a plain login shell
# clones over https, builds with make, uses a venv and pushes. The old /bin/-only shell must fail at that.
#
# DEVPKGS_PKGS=<dir>   reuse already built dev-*.opk, runtime-*.opk + parts instead of building them
# DEVPKGS_FEED=<dir>   store feed that holds the linuxrt package (the glibc runtime is built from this tree)
# DEVPKGS_KEEP=<dir>   keep serial log and server logs there
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
. tools/lib/firnenv.sh
. tools/lib/pidkill.sh
. tools/stdenv/oldshell.sh
export FIRNLIB="$(pwd)/lib"

FEED=${DEVPKGS_FEED:-/srv/store/osum/aktuell}
# 512-byte blocks: every package is stored twice during installation (archive and tree).
BLOCKS=${BLOCKS:-8000000}
INODES=${INODES:-90000}
PORT=${DEVPKGS_PORT:-$(( 21000 + ($$ % 900) ))}
GIT_PORT=$((PORT + 1))
LIMIT=${DEVPKGS_TIMEOUT:-3600}
PROGS="sh ls cat echo sleep mkdir cp chmod rm df grep which env su orientbus act stored opk ota xfx xfxstub tar lxapp"
OPK=$(python3 tools/lib/opkpfad.py)

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
part() { awk -v a="==$1==" -v b="==$2==" '$0==a {f=1; next} $0==b {f=0} f' "$T/guest.clean"; }
expect() { part "$1" "$2" | grep -qE -- "$3" && ok "$4" || bad "$4 (no '$3' in $1)"; }
skip() { echo "DEVPKGS: skipped, $1"; exit 0; }

for tool in qemu-system-x86_64 musl-gcc git python3; do
    command -v "$tool" > /dev/null 2>&1 || skip "$tool is missing"
done
[ -r "$FEED/linuxrt-1.opk" ] || skip "no runtime feed in $FEED"

T=$(mktemp -d)
SERVERS=""
cleanup() {
    for pid in $SERVERS; do kill "$pid" 2> /dev/null; done
    [ -z "${DEVPKGS_KEEP:-}" ] || cp "$T"/*.log "$T"/guest.clean "$DEVPKGS_KEEP/" 2> /dev/null
    rm -rf "$T"
}
trap cleanup EXIT

die() { bad "$1"; tail -15 "$2" | sed 's/^/        /'; echo "DEVPKGS: $pass passed, $fail failed"; exit 1; }

echo "== 1. build =="
mkdir -p "$T/bin" "$T/src" "$T/feed" "$T/key" "$T/fixtures"
cp -r kernel/user/. "$T/src/"
cp tools/xfx/xfxstub.fi "$T/src/"
USRC="$T/src" bash tools/sync/build.sh "$T/bin" 0 $PROGS > "$T/progs.log" 2>&1 || die "programs" "$T/progs.log"
build_old_shell "$T" "$T/bin/crt.o" "$T/oldsh.elf" > "$T/oldsh.log" 2>&1 || die "old shell" "$T/oldsh.log"
"$FIRNC" -c --profile=app -o "$T/fetch.o" kernel/app/fetch.fi > "$T/fetch.log" 2>&1 \
    && ld -T kernel/user/user.ld -o "$T/bin/fetch.elf" "$T/fetch.o" >> "$T/fetch.log" 2>&1 || die "fetch" "$T/fetch.log"
strip --strip-all "$T/bin/fetch.elf"
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$T/setsess" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c > "$T/setsess.log" 2>&1 || die "setsess" "$T/setsess.log"
bash tools/build-kernel.sh "$T/k0.img" --stufe 0 > "$T/kernel.log" 2>&1 || die "kernel" "$T/kernel.log"
ok "kernel and programs"

echo "== 2. signed package source =="
cp "$FEED"/linuxrt-1.opk "$T/feed/"
for archive in "$FEED"/linuxrt.tar.part*; do
    ln -s "$archive" "$T/feed/"
done
if [ -n "${DEVPKGS_PKGS:-}" ]; then
    cp "$DEVPKGS_PKGS"/dev-*.opk "$DEVPKGS_PKGS"/runtime-*.opk "$T/feed/"
    for archive in "$DEVPKGS_PKGS"/{dev,runtime}-*.tar.part*; do ln -s "$(realpath "$archive")" "$T/feed/"; done
else
    python3 -I tools/foreignapps/runtime/mkruntime.py build --out "$T/feed" --launcher "$T/bin/lxapp.elf" \
        > "$T/runtime.log" 2>&1 || die "runtime build" "$T/runtime.log"
    python3 -I tools/devpkgs/mkdevpkgs.py build --out "$T/feed" --launcher "$T/bin/lxapp.elf" > "$T/pkgs.log" 2>&1 \
        || die "package build" "$T/pkgs.log"
fi
python3 "$OPK" schluessel "$T/key" > "$T/sign.log" 2>&1
python3 "$OPK" quelle "$T/feed" --schluessel "$T/key/geheim.key" >> "$T/sign.log" 2>&1 \
    && python3 tools/update/signpak.py "$T/key/geheim.key" "$T/feed"/*.opk >> "$T/sign.log" 2>&1 || die "signing" "$T/sign.log"
python3 tools/ota/mkcerts.py "$T/certs" ota.test 10.0.2.2 > "$T/certs.log" 2>&1 || die "certificates" "$T/certs.log"
python3 -I tools/devpkgs/gate/fixtures.py "$T/fixtures" > "$T/fixtures.log" 2>&1 || die "fixtures" "$T/fixtures.log"
ok "feed, certificates, repository and wheel index"

echo "== 3. servers =="
python3 tools/ota/server.py --wurzel "$T/feed" --port "$PORT" --cert "$T/certs/srv.pem" --key "$T/certs/srv.key" \
    --log "$T/feed-server.log" > "$T/feed-server.out" 2>&1 &
SERVERS="$!"
python3 -I tools/devpkgs/gate/server.py --root "$T/fixtures/www" --repos "$T/fixtures/repos" --port "$GIT_PORT" \
    --cert "$T/certs/srv.pem" --key "$T/certs/srv.key" > "$T/git-server.log" 2>&1 &
SERVERS="$SERVERS $!"
reachable() { # <port> <path>; the certificate names ota.test, not the loopback address
    curl -s --retry 20 --retry-connrefused --retry-delay 1 --cacert "$T/certs/ca.pem" -o /dev/null -f \
        --resolve "ota.test:$1:127.0.0.1" "https://ota.test:$1/$2"
}
reachable "$PORT" INDEX && reachable "$GIT_PORT" simple/devhello/index.html \
    && ok "package and git servers answer" || die "servers" "$T/git-server.log"

echo "== 4. guest =="
printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n' > "$T/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$T/group"
printf 'installieren=admin\nentfernen=admin\nadmins=1000\nautoapps=nein\n' > "$T/store.conf"
printf 'dryfirst jarvis\n' > "$T/policy"
printf 'source=https://10.0.2.2:%s\nname=ota.test\nabstand=3600\nauto=nein\nfrist=15\n' "$PORT" > "$T/ota.conf"
# pip needs a host name: its TLS stack refuses an index addressed by a bare IP.
printf '127.0.0.1 localhost\n10.0.2.2 ota.test\n' > "$T/hosts"
printf '[global]\nindex-url = https://ota.test:%s/simple/\n' "$GIT_PORT" > "$T/pip.conf"
sed "s/__GIT_PORT__/$GIT_PORT/" tools/devpkgs/gate/guest-work.sh > "$T/work.sh"
printf 'cd\ngit --version\nexit\n' > "$T/old.sh"
SPEC=(/lib/ /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf
    /bin/ /t/ /tmp/@1777 /proc/ /dev/ /system/ /etc/ /etc/actions.d/ /etc/orientbus/ /etc/ssl/ /store/ /apps/
    /users/ /users/tester/@700:1000:1000 /var/ /var/log/ /run/ /usr/ /usr/bin/ /srv/)
for p in $PROGS fetch; do SPEC+=("/bin/$p=$T/bin/$p.elf"); done
SPEC+=(/usr/bin/env@/bin/env "/bin/oldsh=$T/oldsh.elf" "/bin/wayd=$T/bin/xfxstub.elf" "/bin/setsess=$T/setsess"
    "/etc/passwd=$T/passwd" "/etc/group=$T/group" /etc/actions.d/store.actions=etc/actions.d/store.actions
    "/etc/orientbus/policy=$T/policy" "/etc/store.conf=$T/store.conf" "/etc/ota.conf=$T/ota.conf"
    "/etc/pip.conf=$T/pip.conf" "/etc/hosts=$T/hosts" "/etc/ssl/roots.pem=$T/certs/ca.pem" "/system/schluessel.pub=$T/key/oeffentlich.key"
    "/srv/devnode-1.0.0.tgz=$T/fixtures/devnode-1.0.0.tgz" "/t/work.sh=$T/work.sh" "/t/old.sh=$T/old.sh"
    /t/s.sh=tools/devpkgs/gate/guest-install.sh)
bash tools/mkfsfi/mkfs.sh build "$T/disk.img" "$BLOCKS" --v3 "--inodes=$INODES" "${SPEC[@]}" > "$T/mkfs.log" 2>&1 \
    || die "disk image" "$T/mkfs.log"
ACCEL="-cpu ${OSUM_CPU:-Haswell}"
[ -r /dev/kvm ] && [ -w /dev/kvm ] && ACCEL="-accel kvm -cpu host"
started=$SECONDS
timeout "$LIMIT" qemu-system-x86_64 $ACCEL -smp 1 -kernel "$T/k0.img" -m 4096 \
    -append "osum vfs nokbd bus nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 script=sh /t/s.sh;exit" \
    -serial "file:$T/guest.log" -display none -no-reboot \
    -netdev user,id=n0 -device e1000,netdev=n0,mac=52:54:00:0a:0b:0c \
    -drive "file=$T/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$T/qemu.log" 2>&1 &
QPID=$!
while kill -0 "$QPID" 2> /dev/null; do
    grep -qa '^==FINISHED==' "$T/guest.log" 2> /dev/null && break
    sleep 5
done
osum_kill_tree "$QPID"
wait "$QPID" 2> /dev/null
tr -cd '\11\12\15\40-\176' < "$T/guest.log" | tr -d '\r' > "$T/guest.clean"
echo "  guest ran $((SECONDS - started)) s"

echo "== 5. verdict =="
grep -qa '^==FINISHED==' "$T/guest.clean" && ok "the guest finished" || bad "the guest did not finish"
expect INSTALL INSTALLED 'phase=(done|fertig)' "dev-all installed through the store"
expect PATH VERSIONS '^path=/users/tester/\.local/bin:/usr/local/bin:/usr/bin:/bin$' "the login shell has the standard PATH"
for version in '^git version' '^Python 3\.' '^gcc .* [0-9]+\.' '^GNU Make' '^v[0-9]+\.' '^OpenSSH_'; do
    expect VERSIONS CLONE "$version" "version line $version"
done
expect BUILD VENV '^cbuild-ok' "make builds and runs the C project"
expect VENV BASHVENV '^wheel-ok' "pip installs into a venv"
expect BASHVENV SCRIPT '/project/\.venv/bin/python' "bash activates the venv"
expect SCRIPT PIPSYSTEM '^envpython-ok 3' "env python3 shebang script runs"
expect PIPSYSTEM NPM 'externally-managed-environment' "system pip refuses"
expect NPM PUSH '^npm-ok' "npm -g installs into the user directory"
expect NPM PUSH '^/users/tester/\.local/bin/devnode' "the npm command is on PATH"
git -C "$T/fixtures/repos/project.git" log --format=%s main 2> /dev/null | grep -q '^change on the device' \
    && ok "the push arrived at the server" || bad "no pushed commit on the server"
expect OLDSHELL REMOVE '(not found|cannot run)' "counter-proof: the /bin/-only shell does not find git"
part OLDSHELL REMOVE | grep -q '^git version' && bad "counter-proof: the old shell ran git" || ok "counter-proof stays red"
part REMOVE FINISHED | grep -q '/usr/bin/gcc' && bad "gcc is still there after removing dev-c" || ok "removing dev-c removes gcc"
expect REMOVE FINISHED '/usr/bin/git' "git survives the removal of dev-c"

[ "$fail" -eq 0 ] || part INSTALL FINISHED | grep -vE '^(elf: |osum: |execas: )' | tail -80 | sed 's/^/        /'
echo "DEVPKGS: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
