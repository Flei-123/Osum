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

for w in python3; do
    command -v "$w" >/dev/null 2>&1 || { echo "S3ACPI: skipped, $w missing"; exit 0; }
done

command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "S3ACPI: skipped, qemu missing"; exit 0; }
command -v iasl >/dev/null 2>&1 || { echo "S3ACPI: skipped, iasl missing"; exit 0; }

echo "== 1. QEMU replay of real corpora + old-code counter-proof =="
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
    # Counter-proof: pre-fix loader (no module-level If) AND pre-fix Name store (always allocates/persists).
    sed -i 's/amlmod\.add(scope, p, end)/amlmod.stat_bad()/' "$T/oldtree/kernel/acpi/aml.fi"
    cmp -s kernel/acpi/aml.fi "$T/oldtree/kernel/acpi/aml.fi" && { bad "counter-proof aml.fi not altered"; exit 1; }
    sed -i 's/let slot: u64 = amlns.node_b(state, node)/let slot: u64 = 0/' "$T/oldtree/kernel/acpi/amlev.fi"
    cmp -s kernel/acpi/amlev.fi "$T/oldtree/kernel/acpi/amlev.fi" && { bad "counter-proof amlev.fi not altered"; exit 1; }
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

echo "== 2. QEMU replay of synthetic module-level If/Else tables (QEMU DSDT without _S3) =="
mkdir -p "$T/asl"
cat > "$T/asl/else_taken.asl" <<'EOF'
DefinitionBlock ("", "SSDT", 2, "TEST", "ELSE", 1) {
    Name (MODS, One)
    Name (FLG0, Zero)
    If ((MODS == Zero)) {
        Name (_S3, Package (0x02) { 0x01, 0x01 })
    } Else {
        If ((!FLG0 && (MODS || FLG0))) {
            Name (_S3, Package (0x02) { 0x06, 0x02 })
        }
    }
}
EOF
cat > "$T/asl/false_no_else.asl" <<'EOF'
DefinitionBlock ("", "SSDT", 2, "TEST", "FALS", 1) {
    Name (MODS, Zero)
    If (MODS) { Name (_S3, Package (0x02) { 0x05, 0x05 }) }
}
EOF
cat > "$T/asl/later_table_a.asl" <<'EOF'
DefinitionBlock ("", "SSDT", 2, "TEST", "LATA", 1) {
    External (SS3X, IntObj)
    Scope (\_SB) { If (SS3X) { Name (\_S3, Package (0x02) { 0x04, 0x02 }) } }
}
EOF
cat > "$T/asl/later_table_b.asl" <<'EOF'
DefinitionBlock ("", "SSDT", 2, "TEST", "LATB", 1) { Name (SS3X, One) }
EOF
cat > "$T/asl/stmt_in_body.asl" <<'EOF'
DefinitionBlock ("", "SSDT", 2, "TEST", "STMT", 1) {
    Name (FLG1, Zero)
    Method (CHK0, 0, NotSerialized) { Return (One) }
    If (CHK0 ()) {
        FLG1 = 0x07
        Name (_S3, Package (0x02) { 0x03, 0x01 })
    }
}
EOF
for f in "$T/asl"/*.asl; do
    iasl -f -p "${f%.asl}" "$f" >/dev/null 2>&1 && [ -s "${f%.asl}.aml" ] || bad "iasl failed on $(basename "$f")"
done

replay_tables() { # tag kernel aml...
    local tag=$1 kern=$2; shift 2
    local args=() f
    for f in "$@"; do args+=(-acpitable "file=$f"); done
    cp "$T/proc.img" "$T/d-$tag.img"
    timeout 180 $QEMU_X86 -kernel "$kern" -m 1024 \
        -global PIIX4_PM.disable_s3=1 "${args[@]}" \
        -append "osum vfs initsh nokbd nosched nofs noring3 script=echo ==S3==;cat /proc/s3;echo ==DONE==;exit" \
        -serial "file:$T/$tag.ser" -display none -no-reboot \
        -drive "file=$T/d-$tag.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -d '\r\000' < "$T/$tag.ser" > "$T/$tag.txt"
}

replay_tables syn-else "$NEW_K" "$T/asl/else_taken.aml"
has "$T/syn-else.txt" "slp_typ_a 6" "Else + nested If: _S3 declared by the taken inner body"
replay_tables syn-false "$NEW_K" "$T/asl/false_no_else.aml"
has "$T/syn-false.txt" "s3 0" "false If without Else: no _S3"
replay_tables syn-later "$NEW_K" "$T/asl/later_table_a.aml" "$T/asl/later_table_b.aml"
has "$T/syn-later.txt" "slp_typ_a 4" "predicate Name lives in a LATER table: body runs after all tables are loaded"
replay_tables syn-stmt "$NEW_K" "$T/asl/stmt_in_body.aml"
has "$T/syn-stmt.txt" "slp_typ_a 3" "method-call predicate, statement before the declaration is skipped"
replay_tables syn-old "$OLD_K" "$T/asl/else_taken.aml"
has "$T/syn-old.txt" "s3 0" "counter-proof loader (no module-level If) misses the synthetic _S3"

echo "== 2b. QEMU amlsoak on real hp-827d tables (300 polls, 0-byte heap leak) =="
run_soak() { # tag kernel mach
    local tag=$1 kern=$2 mach=$3
    local cdir="$T/corp-$mach"
    local args=() f
    for f in "$cdir"/*.aml; do args+=(-acpitable "file=$f"); done
    timeout 60 $QEMU_X86 -kernel "$kern" -m 1024 "${args[@]}"         -append "osum acpiev amlsoak evwait noring3 nofs"         -serial "file:$T/$tag.ser" -display none -no-reboot         -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 || true
    tr -d '\r\000' < "$T/$tag.ser" > "$T/$tag.txt"
}
check_soak_line() { # file want_equal label
    local line h0 h1
    line=$(grep -m1 '^amlsoak: ' "$1" || true)
    h0=$(echo "$line" | sed -n 's/.*heap0=\([0-9]*\).*/\1/p')
    h1=$(echo "$line" | sed -n 's/.*heap1=\([0-9]*\).*/\1/p')
    if [ -z "$h0" ] || [ -z "$h1" ]; then
        bad "$3 -- no amlsoak line"
        return
    fi
    if [ "$2" = 1 ]; then
        [ "$h0" = "$h1" ] && ok "$3 (heap0=$h0 == heap1=$h1)" || bad "$3 -- heap grew ($h0 -> $h1)"
    else
        [ "$h1" -gt "$h0" ] && ok "$3 (heap leaked $h0 -> $h1)" || bad "$3 -- heap did not grow ($h0 -> $h1)"
    fi
}
run_soak hp-soak-new "$NEW_K" hp-827d
check_soak_line "$T/hp-soak-new.txt" 1 "hp-827d amlsoak (new): 300 polls leak 0 bytes"
run_soak hp-soak-old "$OLD_K" hp-827d
check_soak_line "$T/hp-soak-old.txt" 0 "hp-827d amlsoak (old counter-proof): pre-fix Name store exhausts heap"

echo "== 3. standby wish without firmware S3 falls back to screen-off (reply 5) =="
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
