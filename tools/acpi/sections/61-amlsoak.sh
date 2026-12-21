# SPDX-License-Identifier: GPL-2.0-only
# Every event-driven AML read path (lid, _BIF/_BST package, AC, backlight, thermal zones) must give
# its heap back: the namespace heap after 300 rounds equals the heap after the first one. A path that
# keeps its result (package/buffer) fills the 1 MiB heap in minutes on real hardware.
asl_build tools/acpi/asl/thermal.asl "$D/thermal" || { printf '  FAIL  thermal ssdt build\n'; echo fail >> "$RESULTS"; exit 0; }
sed 's/@FULL@/5000/g; s/@STATE@/1/; s/@RATE@/0x200/; s/@REM@/2500/; s/@VOLT@/0x2A30/; s/Method (_BST, 0, NotSerialized)/Name (POLL, Zero)\n            Method (_BST, 0, NotSerialized)/; s/Return (Package (0x04)/POLL = (POLL + One)\n                Return (Package (0x04)/' tools/battery/asl/plain.asl > "$D/bat.asl"
asl_build "$D/bat.asl" "$D/bat" || { printf '  FAIL  battery ssdt build\n'; echo fail >> "$RESULTS"; exit 0; }
TAB=(-acpitable "file=$D/thermal.aml" -acpitable "file=$D/bat.aml")

soak() {
    qstart "$1" "$2" "osum acpiev amlsoak evwait noring3 nofs" "${TAB[@]}"
    qwaitfor "$2" '^amlsoak: ' 600
    qfinish "$2"
    line "$2" '^amlsoak: '
}

check_soak() {
    local out=$1 want_equal=$2 label=$3 h0 h1
    h0=$(val "$out" heap0)
    h1=$(val "$out" heap1)
    if [ -z "$h0" ] || [ -z "$h1" ]; then
        printf '  FAIL  %s: no amlsoak line\n' "$label"; echo fail >> "$RESULTS"; return
    fi
    if [ "$want_equal" = 1 ]; then
        chk "$label: heap after 300 rounds equals heap after round 1" "$h0" "$h1"
    elif [ "$h1" -gt "$h0" ]; then
        printf '  ok    %s (heap %s -> %s)\n' "$label" "$h0" "$h1"; echo ok >> "$RESULTS"
    else
        printf '  FAIL  %s: heap did not grow (%s -> %s)\n' "$label" "$h0" "$h1"; echo fail >> "$RESULTS"
    fi
}

check_soak "$(soak "$K" soak)" 1 "amlsoak"

# Counter-proof: a kernel that never reclaims must leak (otherwise the measurement is blind).
OLD=$D/old
mkdir -p "$OLD"
tar --exclude=.git -cf - . | tar -xf - -C "$OLD"
sed -i 's/^    armed_end = amlns.heap_mark(state)$/    armed_end = 0/' "$OLD/kernel/acpi/amlscratch.fi"
if cmp -s kernel/acpi/amlscratch.fi "$OLD/kernel/acpi/amlscratch.fi"; then
    printf '  FAIL  counter-proof kernel identical to the fixed one\n'; echo fail >> "$RESULTS"; exit 0
fi
if ! (cd "$OLD" && ./tools/build-kernel.sh "$D/old.mb" > "$D/oldbuild.log" 2>&1); then
    printf '  FAIL  counter-proof kernel build\n'; echo fail >> "$RESULTS"; exit 0
fi
check_soak "$(soak "$D/old.mb" soakold)" 0 "counter-proof (no reclaim)"
