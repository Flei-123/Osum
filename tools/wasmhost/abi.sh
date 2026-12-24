#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# ONE APP ABI, OrientOS half: the SAME notebook.wasm (built by Firn, `--target=wasm32-browser`) runs under
# /bin/wasmhost in QEMU and under the node host of the Firn repo (tools/wasm/apphost.mjs), driven by the SAME input
# script. Every stage's frame must have the SAME sha256 on both hosts (same font file, size, scale, theme).
# Stages: empty, typed (click field + text), saved (+ click Save), back (restart, note restored from the app data
# folder), keys (Tab after typed text: traps if a host lends the key buffer to firn_web_text, which frees it). Also: every name of Firn's tools/wasm/app_abi_imports.txt is bound by wasmhost (static) and the imports of
# the notebook and of gallery9 are inside the list.
# Controls: another font changes the node hash; an unlisted name is not bound; a bad input command fails the run.
# Usage: /root/jarvis/bin/heavy bash tools/wasmhost/abi.sh      (WASMHOST_KERNEL=<k0.img>)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/brand-env.sh
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh
summary_begin WASMABI
trap summary_guard EXIT

FIRN_REPO=$(bash tools/lib/firnweb.sh) || exit 1
NOTEBOOK_WASM=${NOTEBOOK_WASM:-$FIRN_REPO/demos/webapp/notebook.wasm}
GALLERY_WASM=${GALLERY_WASM:-$FIRN_REPO/demos/webdemo/gallery9.wasm}
APP_LIST=$FIRN_REPO/tools/wasm/app_abi_imports.txt
NODE_HOST=$FIRN_REPO/tools/wasm/apphost.mjs
FONT=assets/osum-sans.ttf
OTHER_FONT=assets/osum-mono.ttf
SIZE=360x320
D=$(mktemp -d)
trap 'rm -rf "$D"; summary_guard' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { summary_emit "$pass" "$fail"; summary_exit_status; }
for f in "$NOTEBOOK_WASM" "$GALLERY_WASM" "$APP_LIST" "$NODE_HOST" "$FONT" "$OTHER_FONT"; do
    [ -f "$f" ] || { bad "missing $f (set FIRN_REPO)"; finish; exit 1; }
done

echo "== static: the app ABI list against wasmhost and the two apps =="
HOST_SRC=$(cat kernel/user/wasmhost/wh_imports.fi kernel/user/wasmhost/wh_gl_imports.fi)
missing=0
for name in $(sed -n 's/^[a-z]* \(env\|firn\)\.//p' "$APP_LIST"); do
    grep -qF "\"$name\"" <<<"$HOST_SRC" || { bad "wasmhost does not bind $name"; missing=1; }
done
[ $missing = 0 ] && ok "wasmhost binds all $(grep -vc '^#' "$APP_LIST") names of the app ABI"
imports_of() { wasm-objdump -x -j Import "$1" | grep -o '<- .*' | sed 's/^<- //' | sort -u; }
sed -n 's/^[a-z]* //p' "$APP_LIST" | sort -u > "$D/all.txt"
for w in "$NOTEBOOK_WASM" "$GALLERY_WASM"; do
    extra=$(imports_of "$w" | grep -vxF -f "$D/all.txt" || true)
    [ -z "$extra" ] && ok "$(basename "$w"): every import is in the app ABI" || bad "$(basename "$w") imports outside the ABI: $extra"
done
if grep -qF '"firn_web_no_such_import"' <<<"$HOST_SRC"; then bad "control: unknown name is bound"; else ok "control: an unlisted name is not bound by wasmhost"; fi

echo "== node host: the expected pictures =="
INPUT_TYPED='click:180,82;text:hello'
INPUT_SAVED='click:180,82;text:hello;click:142,129'
INPUT_KEYS='click:180,82;text:hello;key:Tab;key:Tab'
node_sha() { # <data-dir> <ppm> <input or ""> [font]
    node "$NODE_HOST" "$NOTEBOOK_WASM" --font="${4:-$FONT}" --size=$SIZE --data-dir="$1" --ppm="$2" ${3:+--input="$3"} \
        | sed -n 's/.*ppm sha256=\([0-9a-f]*\).*/\1/p'
}
N_EMPTY=$(node_sha "$D/n0" "$D/n0.ppm" "")
N_TYPED=$(node_sha "$D/n1" "$D/n1.ppm" "$INPUT_TYPED")
N_SAVED=$(node_sha "$D/n1" "$D/n2.ppm" "$INPUT_SAVED")
N_BACK=$(node_sha "$D/n1" "$D/n3.ppm" "")
N_FONT=$(node_sha "$D/n9" "$D/n9.ppm" "" "$OTHER_FONT")
N_KEYS=$(node_sha "$D/n4" "$D/n4.ppm" "$INPUT_KEYS")
[ -n "$N_EMPTY" ] && [ -n "$N_SAVED" ] && [ -n "$N_BACK" ] && ok "node host renders all stages" || { bad "node host failed"; finish; exit 1; }
[ "$N_FONT" != "$N_EMPTY" ] && ok "control: another font gives another hash (the comparison can go red)" || bad "control: font change not visible in the hash"

echo "== build wasmhost, guest and kernel =="
bash kernel/user/wasmhost/build.sh "$D/wasmhost.elf" > "$D/wh.log" 2>&1 \
    && ok "wasmhost.elf builds" || { bad "wasmhost build"; tail -15 "$D/wh.log"; finish; exit 1; }
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 sh echo ls cat > "$D/prog.log" 2>&1 \
    && ok "guest utils build" || { bad "guest utils build"; tail -10 "$D/prog.log"; finish; exit 1; }
if [ -n "${WASMHOST_KERNEL:-}" ]; then
    cp "$WASMHOST_KERNEL" "$D/k.img"
else
    ./tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.log" 2>&1 \
        && ok "kernel builds" || { bad "kernel build"; tail -10 "$D/k.log"; finish; exit 1; }
fi

cat > "$D/man.info" <<'MANIFEST_END'
manifest=2
id=com.fleitec.notebook
name=Notebook
version=1.0.0
kind=gui
outputs=web
perm=window,storage
web.memory=64
web.fuel=2000000000
MANIFEST_END

RUN="/bin/wasmhost /t/notebook.wasm --headless --cache-dir=/tmp/aot --manifest=/t/man.info --font=/lib/sans.ttf --size=$SIZE --scale=100 --theme=light --no-gpu"
cat > "$D/test.sh" <<SCRIPT_END
echo ==EMPTY==
$RUN --data-dir=/tmp/d0 --dump-ppm=/tmp/p0.ppm
echo ==TYPED==
$RUN --data-dir=/tmp/d1 --input='$INPUT_TYPED' --dump-ppm=/tmp/p1.ppm
echo ==SAVED==
$RUN --data-dir=/tmp/d1 --input='$INPUT_SAVED' --dump-ppm=/tmp/p2.ppm
ls /tmp/d1/kv
cat /tmp/d1/kv/firn.svc.notebook.note
echo ==BACK==
$RUN --data-dir=/tmp/d1 --dump-ppm=/tmp/p3.ppm
echo ==KEYS==
$RUN --data-dir=/tmp/d4 --input='$INPUT_KEYS' --dump-ppm=/tmp/p4.ppm
echo ==BADINPUT==
$RUN --data-dir=/tmp/d2 --input='tap:1,2'
echo ==ALL-DONE==
SCRIPT_END

# --v3 like the shipped image: OFS v2 cuts file names at 23 octets, shorter than an AOT cache entry name.
bash tools/mkfsfi/mkfs.sh build "$D/disk.img" 64000 --v3 \
    /bin/ /lib/ /t/ /tmp/ /proc/ /dev/ /var/ /data/ /etc/ \
    /bin/sh="$D/bin/sh.elf" /bin/echo="$D/bin/echo.elf" /bin/ls="$D/bin/ls.elf" /bin/cat="$D/bin/cat.elf" \
    /bin/wasmhost="$D/wasmhost.elf" /lib/sans.ttf="$FONT" \
    /t/notebook.wasm="$NOTEBOOK_WASM" /t/man.info="$D/man.info" /t/test.sh="$D/test.sh" > "$D/mkfs.log" 2>&1 \
    && ok "disk image builds" || { bad "disk image build"; tail -10 "$D/mkfs.log"; finish; exit 1; }

CPU_ARG="-cpu max"; [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU_ARG="-cpu host"
timeout 900 $QEMU_X86 $CPU_ARG -smp 2 -kernel "$D/k.img" -m 1024 \
    -append "osum vfs script=sh /t/test.sh;exit" \
    -serial "file:$D/ser.txt" -display none -no-reboot \
    -drive "file=$D/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$D/ser.txt" > "$D/klar.txt"
sed -n '/==EMPTY==/,/==ALL-DONE==/p' "$D/klar.txt" | sed 's/^/    /'

sec() { sed -n "/==$1==/,/==$2==/p" "$D/klar.txt"; }
sec_sha() { sec "$1" "$2" | sed -n 's/^wasmhost: ppm sha256=\([0-9a-f]\{64\}\).*/\1/p' | head -n 1; }
sec_has() { sec "$1" "$2" | grep -qaF -- "$3" && ok "$4" || bad "$4 (missing '$3')"; }

grep -qaF "==ALL-DONE==" "$D/klar.txt" && ok "guest completed all sections" || bad "guest did not finish"
O_EMPTY=$(sec_sha EMPTY TYPED); O_TYPED=$(sec_sha TYPED SAVED); O_SAVED=$(sec_sha SAVED BACK); O_BACK=$(sec_sha BACK KEYS); O_KEYS=$(sec_sha KEYS BADINPUT)
same() { [ -n "$2" ] && [ "$2" = "$3" ] && ok "$1: same .wasm, same input, same pixels on node and OrientOS" || bad "$1: orientos=$2 node=$3"; }
same "empty" "$O_EMPTY" "$N_EMPTY"
same "typed" "$O_TYPED" "$N_TYPED"
same "saved" "$O_SAVED" "$N_SAVED"
same "back (restart)" "$O_BACK" "$N_BACK"
same "keys after text" "$O_KEYS" "$N_KEYS"
sec_has SAVED BACK "hello" "the note is stored in the app data folder (kv/firn.svc.notebook.note)"
[ "$O_BACK" != "$O_EMPTY" ] && ok "restart restores the note on OrientOS (picture differs from the empty one)" || bad "restart showed the empty picture"
[ "$O_TYPED" != "$O_EMPTY" ] && [ "$O_SAVED" != "$O_TYPED" ] && ok "typing and Save each change the picture" || bad "input had no effect on the picture"
sec_has BADINPUT ALL-DONE "wasmhost: bad input command" "control: an unknown input command fails instead of being skipped"
finish
