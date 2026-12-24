#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# A WASM package on a real guest: signed .opk -> `opk install` (the same code the Store's `stored` runs) -> start
# through the bundle -> data survives a reboot -> remove. Counter-probe: an image without /bin/wasmhost must refuse
# the install instead of leaving an app that cannot start. The app is pakete/wasm/tally.
# Usage: /root/jarvis/bin/heavy bash tools/wasmstore/run.sh    (WASMSTORE_KERNEL=<k0.img>)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/brand-env.sh
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh
summary_begin WASMSTORE
D=$(mktemp -d)
trap 'rm -rf "$D"; summary_guard' EXIT
FIRN_REPO=$(bash tools/lib/firnweb.sh) || exit 1
APP=pakete/wasm/tally
FONT=assets/osum-sans.ttf
BOOT_SECONDS=900

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { summary_emit "$pass" "$fail" 10; summary_exit_status; }
die() { bad "$1"; [ -z "${2:-}" ] || tail -15 "$2"; finish; exit 1; }

echo "== 1. package, expected pictures, guest programs, kernel =="
python3 tools/sdk/osdk.py build "$APP" --out "$D/pkg" --firn "$FIRN_REPO" > "$D/pkg.log" 2>&1 \
    && ok "tally builds into a .opk" || die "package build" "$D/pkg.log"
OPK=$(python3 tools/lib/opkpfad.py)
mkdir -p "$D/key" "$D/dsrc"
cp "$D"/pkg/feed/*.opk "$D/dsrc/"
PACKAGE=$(basename "$D"/dsrc/*.opk)
python3 "$OPK" schluessel "$D/key" > "$D/sign.log" 2>&1 \
    && python3 "$OPK" quelle "$D/dsrc" --schluessel "$D/key/geheim.key" >> "$D/sign.log" 2>&1 \
    && python3 tools/update/signpak.py "$D/key/geheim.key" "$D/dsrc"/*.opk >> "$D/sign.log" 2>&1 \
    && ok "signed source with $PACKAGE" || die "signing" "$D/sign.log"
INPUT=$(sed -n 's/^input=//p' "$APP/screens")
SIZE=$(sed -n 's/^size=//p' "$APP/screens")
node_sha() { # <ppm> <input or "">
    node "$FIRN_REPO/tools/wasm/apphost.mjs" "$D"/pkg/apps/*.osp/app.wasm --font=$FONT --size="$SIZE" --lang=de \
        --data-dir="$D/node" --ppm="$1" ${2:+--input="$2"} | sed -n 's/.*ppm sha256=\([0-9a-f]*\).*/\1/p'
}
N_FILLED=$(node_sha "$D/n1.ppm" "$INPUT")
N_RESTART=$(node_sha "$D/n2.ppm" "")
[ -n "$N_FILLED" ] && [ -n "$N_RESTART" ] && ok "expected pictures from the node host" || die "node host"

mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 sh echo ls cat opk > "$D/prog.log" 2>&1 \
    && ok "guest programs build" || die "guest programs" "$D/prog.log"
WASMHOST=$(bash tools/lib/extprog.sh wasmhost 2> "$D/wh.log") || die "wasmhost build" "$D/wh.log"
if [ -n "${WASMSTORE_KERNEL:-}" ]; then
    cp "$WASMSTORE_KERNEL" "$D/k.img"
else
    ./tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.log" 2>&1 && ok "kernel builds" || die "kernel build" "$D/k.log"
fi

printf 'lang=de\n' > "$D/locale.conf"
image() { # <disk> [extra mkfs entries...]     (the disk carries every script; the boot picks one)
    local disk=$1; shift
    local -a files=(/bin/ /lib/ /t/ /tmp/ /proc/ /dev/ /var/ /var/log/ /data/ /etc/ /system/ /store/ /apps/ /users/ /dsrc/)
    local p f
    for p in sh echo ls cat opk; do files+=("/bin/$p=$D/bin/$p.elf"); done
    for f in "$D"/dsrc/*; do files+=("/dsrc/$(basename "$f")=$f"); done
    # --v3 like the shipped image (tools/usbimg/build.sh): the bundle start entry is a symlink, which needs OFS v3.
    # /var/log/ holds the action audit: orientbus refuses every writing action (store.refresh) without it.
    bash tools/mkfsfi/mkfs.sh build "$disk" 64000 --v3 --inodes=512 "${files[@]}" "/system/schluessel.pub=$D/key/oeffentlich.key" \
        "/lib/sans.ttf=$FONT" "/etc/locale.conf=$D/locale.conf" \
        "/t/first.sh=$D/first.sh" "/t/second.sh=$D/second.sh" "/t/bare.sh=$D/bare.sh" "$@" > "$D/mkfs.log" 2>&1 \
        || die "disk image" "$D/mkfs.log"
}
boot() { # <disk> <script name, also the log name>
    local cpu="-cpu max"; [ "$OSUM_QEMU_ACCEL" = kvm ] && cpu="-cpu host"
    timeout $BOOT_SECONDS $QEMU_X86 $cpu -smp 2 -kernel "$D/k.img" -m 1024 \
        -append "osum vfs script=sh /t/$2.sh;exit" -serial "file:$D/$2.raw" -display none -no-reboot \
        -drive "file=$1,format=raw,if=ide,index=0" -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/$2.raw" > "$D/$2.txt"
    sed -n '/==BEGIN==/,/==END==/p' "$D/$2.txt" | sed 's/^/    /'
}
has() { grep -qaF -- "$2" "$D/$1.txt" && ok "$3" || bad "$3 (missing '$2')"; }
hasnot() { grep -qaF -- "$2" "$D/$1.txt" && bad "$3 ('$2' is there)" || ok "$3"; }
sha_of() { sed -n 's/^wasmhost: ppm sha256=\([0-9a-f]\{64\}\).*/\1/p' "$D/$1.txt" | head -n 1; }

START="/apps/tally.osp/start --headless --font=/lib/sans.ttf --size=$SIZE --no-gpu"
cat > "$D/first.sh" <<EOS
echo ==BEGIN==
opk install /dsrc/$PACKAGE
echo install-rc=\$?
ls /apps/tally.osp
ls /apps/tally.osp/aot
$START --input='$INPUT' --dump-ppm=/data/tally/p.ppm
echo start-rc=\$?
cat /data/tally/kv/firn.svc.tally.counters
echo ==END==
EOS
cat > "$D/second.sh" <<EOS
echo ==BEGIN==
$START --dump-ppm=/data/tally/p.ppm
opk remove tally
echo remove-rc=\$?
ls /apps
echo ==END==
EOS
cat > "$D/bare.sh" <<EOS
echo ==BEGIN==
opk install /dsrc/$PACKAGE
echo install-rc=\$?
ls /apps
echo ==END==
EOS

echo "== 2. install and first start =="
image "$D/disk.img" "/bin/wasmhost=$WASMHOST"
boot "$D/disk.img" first
has first "install-rc=0" "opk installs the package"
has first "aot cache hit" "the start loads the machine code compiled at install time"
has first "start-rc=0" "the app starts through <bundle>/start"
has first "Runden" "the counters are saved in /data/tally"
[ "$(sha_of first)" = "$N_FILLED" ] && ok "German, same pixels as the node host" \
    || bad "picture differs: guest=$(sha_of first) node=$N_FILLED"

echo "== 3. reboot, then remove =="
boot "$D/disk.img" second
[ "$(sha_of second)" = "$N_RESTART" ] && ok "after the reboot the saved counters are shown again" \
    || bad "picture after reboot: guest=$(sha_of second) node=$N_RESTART"
has second "remove-rc=0" "opk removes the app"
sed -n '/remove-rc=/,/==END==/p' "$D/second.txt" | grep -qa 'tally' && bad "/apps still has tally" \
    || ok "no tally left under /apps"

echo "== 4. counter-probe: the same package on a system without wasmhost =="
image "$D/bare.img"
boot "$D/bare.img" bare
has bare "install-rc=5" "the install is refused with 'needs a system update' (exit 5)"
has bare "needs /bin/wasmhost" "the message names what is missing"
sed -n '/install-rc=/,/==END==/p' "$D/bare.txt" | grep -qa 'tally' && bad "a dead app was left under /apps" \
    || ok "nothing is left under /apps"

if [ -z "${WASMSTORE_HEADLESS_ONLY:-}" ]; then
    . tools/wasmstore/window.sh
    window_part
fi
finish
