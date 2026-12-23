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
ROWS='    var ok: bool = true
    var row: u64 = 0
'
if build_mutant clamp snip/snipcap.fi "$ROWS" "    if n > 8192 {
        n = 8192
    }
$ROWS"; then
    run_cli "$OUT/hi_mut" "/bin/snip,-g,2048,200,400,200,-o,/mut.png" res=2496x1664 uiscale=2 \
        progs="$NOSNIP" xfile="$(mutant_xfile clamp)"
    has "$OUT/hi_mut/serial.txt" "snip: saved /mut.png" "COUNTER-PROBE: the mutant ran and saved"
    guest_png "$OUT/hi_mut" /mut.png
    M=$(cmp_png "$OUT/hi_mut.png" "$OUT/hi_mut/desktop.ppm" 2048 200 400 200)
    num "COUNTER-PROBE: 8192-byte line mutant fails past x=2048 (promille < 900)" "$M" lt 900
else
    bad "COUNTER-PROBE: mutant snip build failed"
fi
