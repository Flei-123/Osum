# SPDX-License-Identifier: GPL-2.0-only
# Section of tools/snip/run.sh (sourced): a 16.6 MB frame with 9984 bytes per row.

run_cli "$OUT/hi_g" "/bin/snip,-g,1900,200,500,300,-o,/wide.png" res=2496x1664 uiscale=2
has "$OUT/hi_g/serial.txt" "snip: saved /wide.png x=1900 y=200 w=500 h=300" "2496x1664: wide crop past x=2048 saved"
guest_png "$OUT/hi_g" /wide.png
G=$(cmp_png "$OUT/hi_g.png" "$OUT/hi_g/desktop.ppm" 1900 200 500 300)
num "2496x1664: wide crop pixels equal to host crop (promille)" "$G" ge 900

bash "$B" "$OUT/hi_q" res=2496x1664 uiscale=2 kbd=yes warten=4 extra="wighalt=90" progs="$PROGS" \
    mon="sendkey print" mon="warte 20" > "$OUT/hi_q.log" 2>&1
S="$OUT/hi_q/serial.txt"
has "$S" "snip: saved $SHOT x=0 y=0 w=2496 h=1664" "2496x1664: Print saves the full screen"
guest_png "$OUT/hi_q" "$SHOT"
G=$(cmp_png "$OUT/hi_q.png" "$OUT/hi_q/desktop.ppm" 0 0 2496 1664)
num "2496x1664: full screen pixels equal to host screendump (promille)" "$G" ge 950

bash "$B" "$OUT/hi_ov" res=2496x1664 uiscale=2 kbd=yes warten=4 extra="wighalt=90" progs="$PROGS" \
    mon="sendkey meta_l-shift-s" mon="warte 18" mon="sendkey esc" mon="warte 8" > "$OUT/hi_ov.log" 2>&1
has "$OUT/hi_ov/serial.txt" "snip: ready" "2496x1664: overlay opened cleanly"
has "$OUT/hi_ov/serial.txt" "snip: cancel" "2496x1664: Esc cancelled cleanly"

# Counter-probe: a capture clamped to 8192 bytes per row must corrupt everything past x=2048.
mkdir -p "$OUT/mutsrc" "$OUT/mutbin"
cp -as "$ROOT/kernel/user/"* "$OUT/mutsrc/"
rm -f "$OUT/mutsrc/snip/snipcap.fi"
python3 - "$ROOT/kernel/user/snip/snipcap.fi" "$OUT/mutsrc/snip/snipcap.fi" <<'PY'
import sys
src = open(sys.argv[1]).read()
mark = "    var ok: bool = true\n    var row: u64 = 0\n"
assert mark in src
open(sys.argv[2], "w").write(src.replace(mark, "    if n > 8192 {\n        n = 8192\n    }\n" + mark))
PY
if USRC="$OUT/mutsrc" bash tools/sync/build.sh "$OUT/mutbin" 0 snip > "$OUT/mutbuild.log" 2>&1; then
    run_cli "$OUT/hi_mut" "/bin/snip,-g,2048,200,400,200,-o,/mut.png" res=2496x1664 uiscale=2 \
        xfile="/bin/snip=$OUT/mutbin/snip.elf@0755"
    guest_png "$OUT/hi_mut" /mut.png
    M=$(cmp_png "$OUT/hi_mut.png" "$OUT/hi_mut/desktop.ppm" 2048 200 400 200)
    num "COUNTER-PROBE: 8192-byte line mutant fails past x=2048 (promille < 900)" "$M" lt 900
else
    bad "COUNTER-PROBE: mutant snip build failed"
fi
