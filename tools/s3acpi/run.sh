#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/s3acpi/run.sh -- S3 ACPI _S3_ lookup on real firmware tables + no-S3 screen-off fallback.
#   bash tools/s3acpi/run.sh [new-kernel.mb] [old-kernel.mb]
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
export FIRNLIB="$HERE/lib"
. tools/lib/firnenv.sh
. tools/lib/qemu.sh

T=$(mktemp -d ${S3ACPI_KEEP:+-p "$S3ACPI_KEEP"})
[ -n "${S3ACPI_KEEP:-}" ] || trap 'rm -rf "$T"' EXIT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF "$2" "$1" && bad "$3 -- '$2' present" || ok "$3"; }

for w in iasl python3; do
    command -v "$w" >/dev/null 2>&1 || { echo "S3ACPI: skipped, $w missing"; exit 0; }
done

echo "== 1. host test on real DSDT/SSDT corpora + synthetic AML =="
mkdir -p "$T/aml"
cat > "$T/aml/ssdt_base.asl" <<'EOF'
DefinitionBlock ("", "DSDT", 2, "TEST", "BASE", 1) { Name (SS3, One) }
EOF
cat > "$T/aml/ssdt_s3.asl" <<'EOF'
DefinitionBlock ("", "SSDT", 2, "TEST", "S3TBL", 1) {
    External (SS3, IntObj)
    If (SS3) { Name (_S3, Package (0x04) { 0x05, 0x03, Zero, Zero }) }
}
EOF
cat > "$T/aml/prefixes.asl" <<'EOF'
DefinitionBlock ("", "DSDT", 2, "TEST", "PREF", 2) {
    Name (_S3, Package (0x02) { 0x0105, 0x00010002 })
    Name (_S4, Package (0x02) { 0x0000000100000006, 0x04 })
    Name (_S5, Package (0x01) { 0x07 })
}
EOF
cat > "$T/aml/varpkg.asl" <<'EOF'
DefinitionBlock ("", "DSDT", 2, "TEST", "VPKG", 2) {
    Name (PKGN, 0x02)
    Name (_S3, Package (PKGN) { 0x05, 0x01 })
}
EOF
cat > "$T/aml/rooted_sb.asl" <<'EOF'
DefinitionBlock ("", "DSDT", 2, "TEST", "RTSB", 2) {
    Scope (\_SB) { Name (\_S3, Package (0x02) { 0x04, 0x02 }) }
}
EOF
cat > "$T/aml/sb_fallback.asl" <<'EOF'
DefinitionBlock ("", "DSDT", 2, "TEST", "SBFB", 2) {
    Scope (\_SB) { Name (_S3, Package (0x02) { 0x03, 0x01 }) }
}
EOF
cat > "$T/aml/ifelse.asl" <<'EOF'
DefinitionBlock ("", "DSDT", 2, "TEST", "IFEL", 2) {
    Name (MODS, One)
    Name (FLG0, Zero)
    If ((MODS == Zero)) {
        Name (_S1, Package (0x02) { One, One })
    } Else {
        If ((!FLG0 && (MODS || FLG0))) {
            Name (_S3, Package (0x02) { 0x06, 0x02 })
        }
    }
}
EOF
cat > "$T/aml/meth_inner.asl" <<'EOF'
DefinitionBlock ("", "DSDT", 2, "TEST", "MINN", 2) {
    Method (DUMM, 0, Serialized) {
        Name (_S3, Package (0x02) { 0x02, 0x02 })
        Return (Zero)
    }
}
EOF
cat > "$T/aml/meth_ret.asl" <<'EOF'
DefinitionBlock ("", "DSDT", 2, "TEST", "MRET", 2) {
    Method (_S3, 0, NotSerialized) {
        Return (Package (0x02) { 0x05, 0x04 })
    }
}
EOF

asl_ok=1
for f in "$T/aml"/*.asl; do
    if ! iasl -f -p "${f%.asl}" "$f" >/dev/null 2>&1 || [ ! -s "${f%.asl}.aml" ]; then
        bad "iasl failed on $(basename "$f")"
        asl_ok=0
    fi
done
[ "$asl_ok" = 1 ] && ok "synthetic ASL tables compiled"

if FIRNLIB="$HERE/lib" "$FIRNC" --profile=app tools/s3acpi/host.fi -o "$T/host" > "$T/host.build" 2>&1; then
    "$T/host" tools/acpi/real "$T/aml" > "$T/host.out" 2>&1
    hrc=$?
    n1=$(grep -c '^OK' "$T/host.out" || true)
    n2=$(grep -c '^FAIL' "$T/host.out" || true)
    grep '^FAIL' "$T/host.out" | head -15
    if [ "$hrc" = 0 ] && [ "$n2" = 0 ] && [ "$n1" -ge 33 ]; then
        ok "host.fi: $n1 checks OK, 0 FAIL"
        pass=$((pass + n1))
    else
        bad "host.fi ($n1 ok, $n2 fail)"
    fi
else
    bad "host.fi build failed"
    head -15 "$T/host.build"
fi

printf 'profile kernel\nimport power.s3acpi\nexport { probe }\nfn probe() -> bool {\n    s3acpi.reset()\n    var a: u64 = 0\n    var b: u64 = 0\n    return s3acpi.find_s3((&a) as u64, (&b) as u64)\n}\n' > "$T/kprobe.fi"
if FIRNLIB="$HERE/lib" "$FIRNC" --profile=kernel -c "$T/kprobe.fi" -o "$T/kprobe.o" > "$T/kp.err" 2>&1; then
    ok "lib/power/s3acpi.fi compiles in profile kernel"
else
    bad "lib/power/s3acpi.fi failed in profile kernel"
    head -10 "$T/kp.err"
fi

if [ -z "${S3ACPI_NOMUT:-}" ]; then
    echo "== 2. mutations (counter-proofs on lib/power/s3acpi.fi) =="
    mut() {
        rm -rf "$T/lib-mut"; mkdir -p "$T/lib-mut/power"
        for d in lib/*; do
            [ "$(basename "$d")" = power ] || ln -sfn "$HERE/$d" "$T/lib-mut/$(basename "$d")"
        done
        for f in lib/power/*.fi; do cp "$f" "$T/lib-mut/power/"; done
        sed -i "$2" "$T/lib-mut/power/s3acpi.fi"
        cmp -s lib/power/s3acpi.fi "$T/lib-mut/power/s3acpi.fi" && { bad "mutation ($1) did not alter s3acpi.fi"; return; }
        if FIRNLIB="$T/lib-mut" "$FIRNC" --profile=app tools/s3acpi/host.fi -o "$T/mhost" 2>/dev/null; then
            local m
            m=$("$T/mhost" tools/acpi/real "$T/aml" 2>&1 | grep -c '^FAIL' || true)
            [ "$m" -gt 0 ] && ok "mutation ($1) -> $m red checks" || bad "mutation ($1) stayed green"
        else
            bad "mutation ($1) failed to compile"
        fi
    }
    mut "skip module-level If (old HP bug)" 's/else if c == 0xA0 {/else if c == 0xA0 \&\& false {/'
    mut "ignore If predicate truth (Surface bug)" 's/if pv\[0\] != 0 {/if true {/'
    mut "ignore SSDT tables" 's/if sig != SEG_DSDT \&\& sig != SEG_SSDT {/if sig != SEG_DSDT {/'
    mut "drop VarPackageOp 0x13" 's/if c != 0x12 \&\& c != 0x13 {/if c != 0x12 {/'
    mut "drop Scope descent" 's/if c == 0x10 {/if c == 0x10 \&\& false {/'
    mut "drop _SB fallback" 's/if s_sb_ok\[n as usize\] != 0 {/if false {/'
    mut "invert checksum check" 's/return (s \& 0xFF) == 0/return (s \& 0xFF) != 0/'
    mut "drop Else branch" 's/if last_if == IF_FALSE {/if false {/'
fi

if ! command -v qemu-system-x86_64 >/dev/null 2>&1 || [ -n "${S3ACPI_HOST_ONLY:-}" ]; then
    echo
    echo "S3ACPI: $pass passed, $fail failed"
    [ "$fail" -eq 0 ]
    exit $?
fi

echo "== 3. QEMU replay of real corpora + old-code counter-proof =="
NEW_K="${1:-}"
OLD_K="${2:-${S3ACPI_OLD:-}}"
if [ -z "$NEW_K" ]; then
    NEW_K="$T/new.mb"
    bash tools/build-kernel.sh "$NEW_K" --stufe 0 > "$T/bnew.txt" 2>&1 \
        && ok "new kernel built" || { bad "new kernel build failed"; tail -8 "$T/bnew.txt"; exit 1; }
fi

if [ -z "$OLD_K" ]; then
    mkdir -p "$T/oldtree"
    for e in lib tools assets etc locale firn.toolchain; do
        [ -e "$HERE/$e" ] && ln -sfn "$HERE/$e" "$T/oldtree/$e"
    done
    cp -a kernel "$T/oldtree/kernel"
    sed -i -e 's/s3acpi\.find_s3((&a) as u64, (&b) as u64)/false/' \
        -e 's/static mut why_nos3: \[u8; 29\] = "S3 not supported by firmware\\0"/static mut why_nos3: [u8; 7] = "no _S3\\0"/' \
        "$T/oldtree/kernel/sched/susp.fi"
    cmp -s kernel/sched/susp.fi "$T/oldtree/kernel/sched/susp.fi" && { bad "counter-proof susp.fi not altered"; exit 1; }
    OLD_K="$T/old.mb"
    ( cd "$T/oldtree" && bash tools/build-kernel.sh "$OLD_K" --stufe 0 > "$T/bold.txt" 2>&1 ) \
        && ok "counter-proof kernel (pre-fix lookup) built" \
        || { bad "counter-proof kernel build failed"; tail -8 "$T/bold.txt"; exit 1; }
fi

mkdir -p "$T/u"
as --64 -o "$T/u/crt.o" kernel/user/crt.s 2>/dev/null || { bad "crt.s assemble"; exit 1; }
for p in sh echo cat; do
    "$FIRNC" "kernel/user/$p.fi" -o "$T/u/$p.o" > "$T/u/$p.err" 2>&1 \
        && ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$T/u/$p.elf" "$T/u/crt.o" "$T/u/$p.o" 2>/dev/null \
        && strip --strip-all "$T/u/$p.elf" \
        || { bad "cannot build $p"; head -5 "$T/u/$p.err"; exit 1; }
done
printf 'root:x:0:0:root:/:/bin/sh\n' > "$T/u/passwd"
bash tools/mkfsfi/mkfs.sh build "$T/proc.img" 8192 /bin/ /etc/ /proc/ \
    /bin/sh="$T/u/sh.elf" /bin/echo="$T/u/echo.elf" /bin/cat="$T/u/cat.elf" \
    /etc/passwd="$T/u/passwd"@644:0:0 > "$T/mkfs.txt" 2>&1 \
    && ok "guest root image built" || { bad "mkfs failed"; tail -5 "$T/mkfs.txt"; exit 1; }

replay_machine() { # tag kernel machine
    local tag=$1 kern=$2 mach=$3
    local cdir="$T/corp-$mach"
    if [ ! -d "$cdir" ]; then
        python3 -I tools/acpi/prep_corpus.py "tools/acpi/real/$mach" "$cdir" >/dev/null || return 1
    fi
    local args=() f
    for f in "$cdir"/*.aml; do
        args+=(-acpitable "file=$f")
    done
    cp "$T/proc.img" "$T/d-$tag.img"
    timeout 180 $QEMU_X86 -kernel "$kern" -m 1024 \
        -global PIIX4_PM.disable_s3=1 "${args[@]}" \
        -append "osum vfs initsh nokbd nosched nofs noring3 script=echo ==S3==;cat /proc/s3;echo ==KLOG==;cat /proc/klog;echo ==DONE==;exit" \
        -serial "file:$T/$tag.ser" -display none -no-reboot \
        -drive "file=$T/d-$tag.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -d '\r\000' < "$T/$tag.ser" > "$T/$tag.txt"
}

replay_machine hp-new "$NEW_K" hp-827d
has "$T/hp-new.txt" "==DONE==" "hp-827d (new): guest script completed"
has "$T/hp-new.txt" "s3 1" "hp-827d (new): /proc/s3 reports s3=1"
has "$T/hp-new.txt" "why 0" "hp-827d (new): /proc/s3 reports why=0"
has "$T/hp-new.txt" "slp_typ_a 5" "hp-827d (new): /proc/s3 reports slp_typ_a=5"
has "$T/hp-new.txt" "slp_typ_b 0" "hp-827d (new): /proc/s3 reports slp_typ_b=0"

replay_machine hp-old "$OLD_K" hp-827d
has "$T/hp-old.txt" "==DONE==" "hp-827d (old counter-proof): guest script completed"
has "$T/hp-old.txt" "s3 0" "hp-827d (old counter-proof): old code missed _S3_ (s3=0)"
has "$T/hp-old.txt" "why 5" "hp-827d (old counter-proof): old code failed with why=5"

replay_machine sl4-new "$NEW_K" surface-laptop-4
has "$T/sl4-new.txt" "==DONE==" "surface-laptop-4: guest script completed"
has "$T/sl4-new.txt" "s3 0" "surface-laptop-4: /proc/s3 reports s3=0 (SS3_==0)"
has "$T/sl4-new.txt" "why 5" "surface-laptop-4: /proc/s3 reports why=5"
has "$T/sl4-new.txt" "why_text S3 not supported by firmware" "surface-laptop-4: /proc/s3 why_text is 'S3 not supported by firmware'"
has "$T/sl4-new.txt" "s3: S3 not supported by firmware" "surface-laptop-4: serial logs 'S3 not supported by firmware'"

replay_machine amd-new "$NEW_K" amd-server
has "$T/amd-new.txt" "==DONE==" "amd-server: guest script completed"
has "$T/amd-new.txt" "s3 0" "amd-server: /proc/s3 reports s3=0"
has "$T/amd-new.txt" "why 5" "amd-server: /proc/s3 reports why=5"
has "$T/amd-new.txt" "why_text S3 not supported by firmware" "amd-server: /proc/s3 why_text is 'S3 not supported by firmware'"
has "$T/amd-new.txt" "s3: S3 not supported by firmware" "amd-server: serial logs 'S3 not supported by firmware'"

echo "== 4. standby wish without firmware S3 falls back to screen-off (reply 5) =="
B4="$T/b4"
mkdir -p "$B4"
if ALLTAGBUILD="$B4/bd" bash tools/alltag/build.sh "$B4/o" desk=no accel=kvm shot=no script=exit \
        progs="standby sh echo" > "$B4/log" 2>&1 && [ -s "$B4/bd/k0.mb" ] && [ -s "$B4/o/disk.img" ]; then
    ok "kernel and root with the window server's files built"
    CRC4=$(python3 -c "import zlib,sys;print('0x%08x' % (zlib.crc32(open(sys.argv[1],'rb').read()) & 0xffffffff))" "$B4/o/disk.img")
    timeout 120 $QEMU_X86 -kernel "$B4/bd/k0.mb" -initrd "$B4/o/disk.img" -m 512 -vga std \
        -global PIIX4_PM.disable_s3=1 \
        -append "osum vfs modfs modcrc=$CRC4 gfx wm wig wmhold wighalt=60 nokbd nosched noproc nofs wigapp=/bin/standby,--wish" \
        -serial "file:$T/wm-nos3.ser" -display none -no-reboot \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -d '\r\000' < "$T/wm-nos3.ser" > "$T/wm-nos3.txt"
    has "$T/wm-nos3.txt" "s3: S3 not supported by firmware" "no-S3 firmware: kernel logs 'S3 not supported by firmware'"
    has "$T/wm-nos3.txt" "standby: reply=5" "no-S3 firmware: standby wish answers 5 (screen off)"
    hasnot "$T/wm-nos3.txt" "standby: reply=3" "no-S3 firmware: old 'unsupported' answer 3 is gone"
else
    bad "alltag build for the standby wish failed"
    tail -8 "$B4/log"
fi

echo
echo "S3ACPI: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
