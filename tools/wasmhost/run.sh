#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/brand-env.sh
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh
summary_begin WASMHOST
trap summary_guard EXIT

export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
D=${WASMHOST_WORKDIR:-$(mktemp -d)}
mkdir -p "$D"
[ -n "${WASMHOST_WORKDIR:-}" ] || trap 'rm -rf "$D"; summary_guard' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 (missing '$2')"; }

GALLERY_WASM=${GALLERY_WASM:-/root/jarvis/projects/u_DiS4in7esMF1/firn/demos/webdemo/gallery9.wasm}
[ -f "$GALLERY_WASM" ] || { bad "gallery9.wasm missing at $GALLERY_WASM"; summary_emit "$pass" "$fail"; exit 1; }
GAL_HASH32=$(sha256sum "$GALLERY_WASM" | cut -c1-32)

python3 tools/wasmhost/mkprobes.py "$D/probes" \
    && ok "wasm security & gpu probes generated" || { bad "mkprobes.py"; summary_emit "$pass" "$fail"; exit 1; }
STO_HASH32=$(sha256sum "$D/probes/storage_probe.wasm" | cut -c1-32)
GL_HASH32=$(sha256sum "$D/probes/gl_probe.wasm" | cut -c1-32)

bash kernel/user/wasmhost/build.sh "$D/wasmhost.elf" > "$D/wh.log" 2>&1 \
    && ok "wasmhost.elf builds" || { bad "wasmhost build"; tail -15 "$D/wh.log"; summary_emit "$pass" "$fail"; exit 1; }

mkdir -p "$D/bin"
PROGS="sh echo ls cat cp apprights"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/prog.log" 2>&1 \
    && ok "guest utils build" || { bad "guest utils build"; tail -10 "$D/prog.log"; summary_emit "$pass" "$fail"; exit 1; }

if [ -n "${WASMHOST_KERNEL:-}" ]; then
    cp "$WASMHOST_KERNEL" "$D/k.img"
    ok "kernel supplied"
else
    ./tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.log" 2>&1 \
        && ok "kernel builds" || { bad "kernel build"; tail -10 "$D/k.log"; summary_emit "$pass" "$fail"; exit 1; }
fi

cat > "$D/man-ok.info" <<'EOF'
manifest=2
id=com.fleitec.probe
name=Probe
version=1.0.0
kind=gui
outputs=web
perm=window,storage,gpu
web.memory=16
web.fuel=500000
EOF

cat > "$D/man-nosto.info" <<'EOF'
manifest=2
id=com.fleitec.nosto
name=NoSto
version=1.0.0
kind=gui
outputs=web
perm=window
web.memory=16
web.fuel=500000
EOF

cat > "$D/bundle.info" <<'EOF'
manifest=2
id=com.fleitec.wprobe
name=WProbe
version=1.0.0
kind=gui
outputs=web
perm=window,storage
sandbox=files
net=none
web.memory=16
web.fuel=500000
EOF

cat > "$D/man-bad.info" <<'EOF'
manifest=2
id=../escape
name=Evil
perm=fs.home
EOF

cat > "$D/test.sh" <<EOS
echo ==PRE-COLD==
/bin/wasmhost /t/gallery9.wasm --precompile --cache-dir=/tmp/aot2
echo ==PRE-START==
/bin/wasmhost /t/gallery9.wasm --font=/lib/sans.ttf --cache-dir=/tmp/aot2 --size=400x300 --scale=100 --theme=light --no-gpu --dump-ppm=/tmp/sw0.ppm
echo ==PRE-AGAIN==
/bin/wasmhost /t/gallery9.wasm --precompile --cache-dir=/tmp/aot2
echo ==PRE-EVICT==
/bin/wasmhost --evict=/t/gallery9.wasm --cache-dir=/tmp/aot2
/bin/wasmhost /t/gallery9.wasm --precompile --cache-dir=/tmp/aot2
echo ==PRE-NOCACHE==
/bin/wasmhost /t/gallery9.wasm --precompile --no-cache
echo ==AOT-COLD==
/bin/wasmhost /t/gallery9.wasm --font=/lib/sans.ttf --cache-dir=/tmp/aot --size=400x300 --scale=100 --theme=light --no-gpu --dump-ppm=/tmp/sw1.ppm
echo ==AOT-WARM==
/bin/wasmhost /t/gallery9.wasm --font=/lib/sans.ttf --cache-dir=/tmp/aot --size=400x300 --scale=100 --theme=light --no-gpu --dump-ppm=/tmp/sw2.ppm
echo ==AOT-TAMPER==
echo CORRUPTED > /tmp/aot/${GAL_HASH32}.aot
/bin/wasmhost /t/gallery9.wasm --font=/lib/sans.ttf --cache-dir=/tmp/aot --size=400x300 --scale=100 --theme=light --no-gpu --dump-ppm=/tmp/sw3.ppm
echo ==GL-ON==
/bin/wasmhost /t/gl_probe.wasm --no-cache --gpu --size=64x64 --dump-ppm=/tmp/gl.ppm
echo ==GL-OFF==
/bin/wasmhost /t/gl_probe.wasm --no-cache --no-gpu --headless
echo ==STORAGE-ALLOWED==
/bin/wasmhost /t/storage_probe.wasm --no-cache --headless --manifest=/t/man-ok.info --data-dir=/tmp/appdata
echo ==STORAGE-DENIED==
/bin/wasmhost /t/storage_probe.wasm --no-cache --headless --manifest=/t/man-nosto.info --data-dir=/tmp/appdata2
echo ==MANIFEST-BAD==
/bin/wasmhost /t/storage_probe.wasm --no-cache --headless --manifest=/t/man-bad.info
echo ==ESCAPE-IMPORT==
/bin/wasmhost /t/evil_import.wasm --no-cache --headless --manifest=/t/man-ok.info
echo ==ESCAPE-FUEL==
/bin/wasmhost /t/loop_probe.wasm --no-cache --headless --manifest=/t/man-ok.info --fuel=20000
echo ==ESCAPE-OOM-INIT==
/bin/wasmhost /t/oom_init.wasm --no-cache --headless --manifest=/t/man-ok.info
echo ==ESCAPE-OOM-GROW==
/bin/wasmhost /t/oom_grow.wasm --no-cache --headless --manifest=/t/man-ok.info
echo ==BUNDLE-LOAD==
apprights load
echo ==BUNDLE-PRE==
/bin/wasmhost --bundle=/apps/wprobe.osp --precompile
ls /apps/wprobe.osp/aot
echo ==BUNDLE-RUN==
/apps/wprobe.osp/start --headless
ls /data/wprobe
echo ==BUNDLE-CONFINED==
/apps/wprobe.osp/start --headless --cache-dir=/tmp/aotx
echo ==BUNDLE-CONTROL==
/bin/wasmhost --bundle=/apps/wprobe.osp --headless --cache-dir=/tmp/aoty
ls /tmp/aotx
ls /tmp/aoty
echo ==GUARD-OOB-COLD==
/bin/wasmhost /t/oob_probe.wasm --headless --cache-dir=/tmp/aotg --manifest=/t/man-ok.info
echo ==GUARD-OOB-WARM==
/bin/wasmhost /t/oob_probe.wasm --headless --cache-dir=/tmp/aotg --manifest=/t/man-ok.info
echo ==GUARD-REAL-SEGV==
/bin/wasmhost --selftest-segv
echo ==ATOMIC-SWAP-V1==
/bin/wasmhost --bundle=/apps/swapapp.osp --precompile
cat /apps/swapapp.osp/aot/current
ls /apps/swapapp.osp/aot
echo ==ATOMIC-SWAP-CRASH-TMP==
echo HALFWRITTEN > /apps/swapapp.osp/aot/deadbeef000000000000000000000000.aot.tmp
/apps/swapapp.osp/start --headless
cat /apps/swapapp.osp/aot/current
echo ==ATOMIC-SWAP-V2==
cp /t/gl_probe.wasm /apps/swapapp.osp/app.wasm
/bin/wasmhost --bundle=/apps/swapapp.osp --precompile
cat /apps/swapapp.osp/aot/current
ls /apps/swapapp.osp/aot
/bin/wasmhost /t/storage_probe.wasm --headless --cache-dir=/apps/swapapp.osp/aot --manifest=/t/man-ok.info
/apps/swapapp.osp/start --headless --gpu
echo ==ATOMIC-SWAP-CLEANUP==
/bin/wasmhost --bundle=/apps/swapapp.osp --cleanup
ls /apps/swapapp.osp/aot
echo ==ALL-DONE==
EOS

# --v3 like the shipped image: OFS v2 cuts file names at 23 octets, shorter than an AOT cache entry name.
bash tools/mkfsfi/mkfs.sh build "$D/disk.img" 32000 --v3 \
    /bin/ /lib/ /t/ /tmp/ /proc/ /dev/ /var/ /apps/ /apps/wprobe.osp/ /data/ /system/ /etc/ \
    /apps/wprobe.osp/INFO="$D/bundle.info" /apps/wprobe.osp/app.wasm="$D/probes/storage_probe.wasm" \
    /apps/wprobe.osp/start="$D/wasmhost.elf" /bin/apprights="$D/bin/apprights.elf" \
    /bin/sh="$D/bin/sh.elf" /bin/echo="$D/bin/echo.elf" /bin/ls="$D/bin/ls.elf" \
    /bin/cat="$D/bin/cat.elf" /bin/cp="$D/bin/cp.elf" \
    /apps/swapapp.osp/ /apps/swapapp.osp/INFO="$D/man-ok.info" \
    /apps/swapapp.osp/app.wasm="$D/probes/storage_probe.wasm" \
    /apps/swapapp.osp/start="$D/wasmhost.elf" \
    /t/oob_probe.wasm="$D/probes/oob_probe.wasm" \
    /bin/wasmhost="$D/wasmhost.elf" \
    /lib/sans.ttf=assets/osum-sans.ttf \
    /t/gallery9.wasm="$GALLERY_WASM" \
    /t/gl_probe.wasm="$D/probes/gl_probe.wasm" \
    /t/storage_probe.wasm="$D/probes/storage_probe.wasm" \
    /t/evil_import.wasm="$D/probes/evil_import.wasm" \
    /t/loop_probe.wasm="$D/probes/loop_probe.wasm" \
    /t/oom_init.wasm="$D/probes/oom_init.wasm" \
    /t/oom_grow.wasm="$D/probes/oom_grow.wasm" \
    /t/man-ok.info="$D/man-ok.info" \
    /t/man-nosto.info="$D/man-nosto.info" \
    /t/man-bad.info="$D/man-bad.info" \
    /t/test.sh="$D/test.sh" > "$D/mkfs.log" 2>&1 \
    && ok "disk image builds" || { bad "disk image build"; tail -10 "$D/mkfs.log"; summary_emit "$pass" "$fail"; exit 1; }

CPU_ARG="-cpu max"; [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU_ARG="-cpu host"
timeout 300 $QEMU_X86 $CPU_ARG -smp 2 -kernel "$D/k.img" -m 1024 \
    -append "osum vfs script=sh /t/test.sh;exit" \
    -serial "file:$D/ser.txt" -display none -no-reboot \
    -drive "file=$D/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$D/ser.txt" > "$D/klar.txt"

sed -n '/==PRE-COLD==/,/==ALL-DONE==/p' "$D/klar.txt" | sed 's/^/    /' || true

sec_has() {
    local start=$1 end=$2 pat=$3 label=$4
    if sed -n "/$start/,/$end/p" "$D/klar.txt" | grep -qaF -- "$pat"; then
        ok "$label"
    else
        bad "$label (missing '$pat' between $start..$end)"
    fi
}

sec_sha() {
    sed -n "/$1/,/$2/p" "$D/klar.txt" | sed -n 's/^wasmhost: ppm sha256=\([0-9a-f]\{64\}\).*/\1/p' | head -n 1
}

has "$D/klar.txt" "==ALL-DONE==" "guest completed all sections"
sec_has "==PRE-COLD==" "==PRE-START==" "wasmhost: aot cache miss" "install-time precompile compiles the module"
sec_has "==PRE-COLD==" "==PRE-START==" "wasmhost: precompiled" "precompile mode exits after filling the cache"
sec_has "==PRE-START==" "==PRE-AGAIN==" "wasmhost: aot cache hit" "app start after precompile loads cached code (no compile)"
sec_has "==PRE-AGAIN==" "==PRE-EVICT==" "wasmhost: aot cache hit" "second precompile is idempotent (cache hit)"
sec_has "==PRE-EVICT==" "==PRE-NOCACHE==" "wasmhost: evicted old cache entry" "update evicts the replaced module entry"
sec_has "==PRE-EVICT==" "==PRE-NOCACHE==" "wasmhost: aot cache miss" "evicted entry is recompiled"
sec_has "==PRE-NOCACHE==" "==AOT-COLD==" "needs the cache" "precompile without cache is refused"
S0=$(sec_sha "==PRE-START==" "==PRE-AGAIN==")
sec_has "==AOT-COLD==" "==AOT-WARM==" "wasmhost: aot cache miss" "aot cold run is cache miss"
sec_has "==AOT-COLD==" "==AOT-WARM==" "wasmhost: ppm written frames=1" "gallery9 renders frame via software canvas"
sec_has "==AOT-WARM==" "==AOT-TAMPER==" "wasmhost: aot cache hit" "aot warm run is cache hit"
S1=$(sec_sha "==AOT-COLD==" "==AOT-WARM==")
S2=$(sec_sha "==AOT-WARM==" "==AOT-TAMPER==")
S3=$(sec_sha "==AOT-TAMPER==" "==GL-ON==")
if [ -n "$S0" ] && [ "$S0" = "$S1" ]; then ok "precompiled code renders the same PPM ($S0)"; else bad "precompiled PPM mismatch ($S0 vs $S1)"; fi
if [ -n "$S1" ] && [ "$S1" = "$S2" ]; then ok "warm AOT cache produces identical PPM ($S1)"; else bad "warm PPM mismatch ($S1 vs $S2)"; fi
sec_has "==AOT-TAMPER==" "==GL-ON==" "wasmhost: aot cache miss" "tampered AOT cache rejected and recompiled"
if [ -n "$S1" ] && [ "$S1" = "$S3" ]; then ok "recompiled PPM matches original"; else bad "recompiled PPM mismatch ($S1 vs $S3)"; fi
sec_has "==GL-ON==" "==GL-OFF==" "GL-OK" "gpu bridge firn_gl_* clear + instanced quad + read_pixels"
sec_has "==GL-ON==" "==GL-OFF==" "wasmhost: ppm written frames=1" "gpu bridge presents framebuffer to PPM"
sec_has "==GL-OFF==" "==STORAGE-ALLOWED==" "GL-OFF" "gpu bridge honors --no-gpu"
sec_has "==STORAGE-ALLOWED==" "==STORAGE-DENIED==" "STO-OK" "isolated app storage roundtrip succeeds"
sec_has "==STORAGE-ALLOWED==" "==STORAGE-DENIED==" "wasmhost: storage_denied=4" "4 path-escape attempts blocked"
sec_has "==STORAGE-ALLOWED==" "==STORAGE-DENIED==" "CLIP-DENIED" "clipboard write blocked when not in manifest"
sec_has "==STORAGE-DENIED==" "==MANIFEST-BAD==" "STO-NO" "storage blocked when not in manifest"
sec_has "==MANIFEST-BAD==" "==ESCAPE-IMPORT==" "wasmhost: manifest rejected" "invalid manifest (../id, fs.home) rejected"
sec_has "==ESCAPE-IMPORT==" "==ESCAPE-FUEL==" "wasmhost: blocked disallowed import" "disallowed import wasi path_open blocked"
sec_has "==ESCAPE-FUEL==" "==ESCAPE-OOM-INIT==" "wasmhost: blocked fuel limit" "infinite loop aborted by fuel limit"
sec_has "==ESCAPE-OOM-INIT==" "==ESCAPE-OOM-GROW==" "wasmhost: blocked memory limit" "32 MiB initial memory blocked under 16 MiB cap"
sec_has "==ESCAPE-OOM-GROW==" "==BUNDLE-LOAD==" "OOM-GROW-DENIED" "memory.grow beyond 16 MiB cap cleanly returns -1"

sec_has "==BUNDLE-LOAD==" "==BUNDLE-PRE==" "apprights: load" "apprights load reads the wasm bundle INFO (sandbox=files)"
sec_has "==BUNDLE-PRE==" "==BUNDLE-RUN==" "wasmhost: precompiled" "bundle install step fills <bundle>/aot"
sec_has "==BUNDLE-RUN==" "==BUNDLE-CONFINED==" "wasmhost: aot cache hit" "bundle start (argv0 = <bundle>/start) loads the cached code"
sec_has "==BUNDLE-RUN==" "==BUNDLE-CONFINED==" "STO-OK" "bundle app stores into its own /data/<id> as a confined process"
sec_has "==BUNDLE-CONFINED==" "==BUNDLE-CONTROL==" "STO-OK" "confined bundle app still runs when it cannot write a cache"
AOT_LINES=$(sed -n '/==BUNDLE-CONTROL==/,/==GUARD-OOB-COLD==/p' "$D/klar.txt" | grep -ac '\.aot')
[ "$AOT_LINES" = 1 ] && ok "kernel sandbox: only the unconfined control wrote a cache file outside the bundle" || bad "expected exactly 1 .aot listing (control), got $AOT_LINES"


sec_not() {
    local start=$1 end=$2 pat=$3 label=$4
    if sed -n "/$start/,/$end/p" "$D/klar.txt" | grep -qaF -- "$pat"; then
        bad "$label (unexpected '$pat' between $start..$end)"
    else
        ok "$label"
    fi
}

sec_has "==GUARD-OOB-COLD==" "==GUARD-OOB-WARM==" "wasmhost: aot features guard=1" "guard-region mode active on OrientOS (cold)"
sec_has "==GUARD-OOB-COLD==" "==GUARD-OOB-WARM==" "-> caught SEG" "guard-mode OOB load triggers hardware MMU SIGSEGV (cold)"
sec_has "==GUARD-OOB-COLD==" "==GUARD-OOB-WARM==" "wasmhost: start trap=101" "guard-mode OOB load cleanly traps with T_MEMORY=101 (cold)"
sec_not "==GUARD-OOB-COLD==" "==GUARD-OOB-WARM==" "OOB-NO-TRAP" "guard-mode OOB load never executes past faulting instruction (cold)"
sec_has "==GUARD-OOB-WARM==" "==GUARD-REAL-SEGV==" "wasmhost: aot cache hit" "guard-mode OOB probe loads from AOT cache (warm)"
sec_has "==GUARD-OOB-WARM==" "==GUARD-REAL-SEGV==" "-> caught SEG" "guard-mode OOB load triggers hardware MMU SIGSEGV (warm)"
sec_has "==GUARD-OOB-WARM==" "==GUARD-REAL-SEGV==" "wasmhost: start trap=101" "guard-mode OOB load cleanly traps with T_MEMORY=101 (warm cache hit)"
sec_not "==GUARD-OOB-WARM==" "==GUARD-REAL-SEGV==" "OOB-NO-TRAP" "guard-mode OOB load never executes past faulting instruction (warm)"
sec_has "==GUARD-REAL-SEGV==" "==ATOMIC-SWAP-V1==" "wasmhost: selftest-segv guard=1" "non-WASM SIGSEGV counter-proof runs with guard handler armed"
sec_has "==GUARD-REAL-SEGV==" "==ATOMIC-SWAP-V1==" "process killed" "non-WASM SIGSEGV outside WASM code still crashes the process"
sec_not "==GUARD-REAL-SEGV==" "==ATOMIC-SWAP-V1==" "SURVIVED" "non-WASM SIGSEGV never survives"

sec_has "==ATOMIC-SWAP-V1==" "==ATOMIC-SWAP-CRASH-TMP==" "${STO_HASH32}.aot" "atomic precompile v1 creates <sha256>.aot and updates current"
sec_has "==ATOMIC-SWAP-CRASH-TMP==" "==ATOMIC-SWAP-V2==" "wasmhost: aot cache hit" "leftover .tmp from simulated crash leaves v1 cache usable"
sec_has "==ATOMIC-SWAP-CRASH-TMP==" "==ATOMIC-SWAP-V2==" "${STO_HASH32}.aot" "simulated mid-compile crash leaves current pointing at v1"
sec_has "==ATOMIC-SWAP-V2==" "==ATOMIC-SWAP-CLEANUP==" "${GL_HASH32}.aot" "atomic update swaps current to v2 <sha256>.aot"
sec_not "==ATOMIC-SWAP-V2==" "==ATOMIC-SWAP-CLEANUP==" ".tmp" "clean precompile removes orphaned .tmp leftover"
sec_has "==ATOMIC-SWAP-V2==" "==ATOMIC-SWAP-CLEANUP==" "GL-OK" "updated bundle runs v2 from swapped AOT cache"
sec_has "==ATOMIC-SWAP-V2==" "==ATOMIC-SWAP-CLEANUP==" "STO-OK" "previous v1 AOT entry stays intact across swap window"
sec_has "==ATOMIC-SWAP-CLEANUP==" "==ALL-DONE==" "wasmhost: cache cleaned" "cleanup command finishes cleanly"
sec_has "==ATOMIC-SWAP-CLEANUP==" "==ALL-DONE==" "${GL_HASH32}.aot" "cleanup keeps active v2 .aot entry"
sec_not "==ATOMIC-SWAP-CLEANUP==" "==ALL-DONE==" "${STO_HASH32}.aot" "cleanup removes obsolete v1 .aot entry"

summary_emit "$pass" "$fail"
summary_exit_status
