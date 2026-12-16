#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/exptransfer/run.sh -- Unit + QEMU visual/functional gate for Explorer file transfer dialog.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh

OUT=$(mktemp -d)
trap '[ -n "${EXPTRANSFER_KEEP:-}" ] && cp -r "$OUT" "$EXPTRANSFER_KEEP"; rm -rf "$OUT"' EXIT
SHOTS=${EXPTRANSFER_SHOTS:-}
BUILD_SHARED="$OUT/build"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

echo "== 1. Host unit tests (lib/transfer: jobstate, metrics, format) =="
if FIRNLIB="$ROOT/lib" "$FIRNC" --profile=app tools/exptransfer/test_job.fi -o "$OUT/test_job" > "$OUT/unit.log" 2>&1 \
   && "$OUT/test_job" >> "$OUT/unit.log" 2>&1 && grep -q "TRANSFER_UNIT: passed" "$OUT/unit.log"; then
    ok "lib/transfer host unit tests passed"
else
    bad "lib/transfer host unit tests failed"
    tail -n 20 "$OUT/unit.log"
fi

EDID150=$(python3 -I tools/fracscale/edid.py 293 165)

run_eh6() {
    local tree=$1 out=$2 mode=$3 scale=$4 lang=$5 flag=$6 dreh=$7 rebuild=$8 extra_k=$9
    local extra_args="vfs nostart $extra_k wigapp=/bin/explorer,$flag"
    if [ "$rebuild" = 1 ]; then
        ( cd "$tree" && DESIGNREBUILD=1 DESIGNBUILD="$BUILD_SHARED" bash tools/design/eh6.sh "$out" \
            res=1920x1080 accel=kvm tafel=nein lang="$lang" mode="$mode" uiscale="$scale" "extra=$extra_args" \
            drehbuch="$dreh" ) > "$out.log" 2>&1
    else
        ( cd "$tree" && DESIGNBUILD="$BUILD_SHARED" bash tools/design/eh6.sh "$out" \
            res=1920x1080 accel=kvm tafel=nein lang="$lang" mode="$mode" uiscale="$scale" "extra=$extra_args" \
            drehbuch="$dreh" ) > "$out.log" 2>&1
    fi
    [ -s "$out/serial.txt" ] && grep -aq "explorer: xfer open" "$out/serial.txt"
}

cat > "$OUT/dreh-interact.txt" <<'EOF'
warteauf explorer: xfer geom key=570 || 240
warte 4
foto 01-shot
marke explorer: xfer act
taste d
warteneu explorer: xfer act || 30
warte 4
foto 02-collapsed
marke explorer: xfer act
taste p
warteneu explorer: xfer act || 30
warte 4
foto 03-paused
EOF

cat > "$OUT/dreh-shot.txt" <<'EOF'
warteauf explorer: xfer geom key=570 || 240
warte 5
foto 01-shot
EOF

check_case() {
    local name=$1 mode=$2 scale=$3 lang=$4 flag=$5 dreh=$6 tone=$7 acts=$8 rebuild=$9 extra_k=${10:-}
    local dir="$OUT/$name"
    if run_eh6 "$ROOT" "$dir" "$mode" "$scale" "$lang" "$flag" "$dreh" "$rebuild" "$extra_k"; then
        ok "$name guest ran"
        python3 -I "$ROOT/tools/exptransfer/check.py" visual "$name" "$dir" "$mode" "$tone" "$acts" "$SHOTS" > "$dir.checks" 2>&1
        while read -r _ cname state note; do
            if [ "$state" = ok ]; then ok "$cname ($note)"; else bad "$cname -- $note"; fi
        done < "$dir.checks"
    else
        bad "$name guest failed"
        tail -n 15 "$dir.log"
    fi
}

echo
echo "== 2. QEMU visual & interactive matrix (100/150/200%, Light & Dark, DE & EN) =="
check_case light_100_de light 1 de --transfer-demo "$OUT/dreh-interact.txt" green 2 1 ""
check_case dark_100_de  dark  1 de --transfer-demo "$OUT/dreh-interact.txt" green 2 0 ""
check_case light_150_de light 1 de --transfer-demo "$OUT/dreh-shot.txt" green 0 0 "edid=$EDID150"
check_case dark_150_en  dark  1 en --transfer-demo-paused "$OUT/dreh-shot.txt" amber 0 0 "edid=$EDID150"
check_case light_200_de light 2 de --transfer-demo "$OUT/dreh-shot.txt" green 0 0 ""
check_case dark_200_en  dark  2 en --transfer-demo-multi "$OUT/dreh-shot.txt" green 0 0 ""

echo

echo
echo "== 2b. Real non-blocking copy + delete of seeded folder tree in QEMU =="
SEED="$OUT/seed.bin"
dd if=/dev/zero bs=1024 count=48 of="$SEED" 2>/dev/null
cat > "$OUT/dreh-real.txt" <<'EOF'
warteauf explorer: ready || 240
warte 4
klickauf ftabzeile0
warte 2
marke explorer: clip n=
taste ctrl-c
warteneu explorer: clip n=[0-9]+ || 40
taste ctrl-l
warte 2
# Typing "/" needs lang=en (the de layout turns the slash key into "-"). The path field is pre-filled with
# "/xfersrc" (8 chars); Ctrl+L toggles and the field keeps focus after Enter, so Esc precedes Ctrl+V.
taste backspace
taste backspace
taste backspace
taste backspace
taste backspace
taste backspace
taste backspace
taste backspace
tippe /xferdst
taste ret
warte 3
taste esc
warte 2
marke explorer: xfer done
taste ctrl-v
warteneu explorer: xfer done || 60
warte 3
foto 01-real-copied
EOF
( cd "$ROOT" && export EH_MKFS_EXTRA="/proc/ /xfersrc/ /xfersrc/pack/ /xfersrc/pack/f1.bin=$SEED@0644 /xfersrc/pack/f2.bin=$SEED@0644 /xfersrc/pack/f3.bin=$SEED@0644 /xfersrc/pack/f4.bin=$SEED@0644 /xfersrc/pack/f5.bin=$SEED@0644 /xfersrc/pack/f6.bin=$SEED@0644 /xferdst/"; DESIGNBUILD="$BUILD_SHARED" bash tools/design/eh6.sh "$OUT/real_copy"   res=1920x1080 accel=kvm tafel=nein lang=en mode=light uiscale=1   "extra=vfs nostart wigapp=/bin/explorer,/xfersrc" drehbuch="$OUT/dreh-real.txt" ) > "$OUT/real_copy.log" 2>&1
if [ -s "$OUT/real_copy/serial.txt" ] && grep -aq "explorer: xfer done items=7 rc=0" "$OUT/real_copy/serial.txt"; then
    ok "real_copy: non-blocking folder tree copy completed (items=7 rc=0)"
else
    bad "real_copy: expected 'explorer: xfer done items=7 rc=0'"
    tail -n 5 "$OUT/real_copy.log"
    grep -a "explorer:" "$OUT/real_copy/serial.txt" 2>/dev/null | tail -n 15
fi

echo "== 3. Counter-probe: mutated graph without curve fill turns red =="
if [ -z "${EXPTRANSFER_NOMUT:-}" ]; then
    MT="$OUT/mut"
    mkdir -p "$MT"
    tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$MT" -xf -
    sed -i 's/fill_curve(z, ix, iy, prog_w, ih, hist, hist_n, curve_fill, curve_edge)/if false { fill_curve(z, ix, iy, prog_w, ih, hist, hist_n, curve_fill, curve_edge) }/' "$MT/kernel/user/uikit/uitransfer.fi"
    sed -i 's/if prog_w > 0 {/if false {/' "$MT/kernel/user/uikit/uitransfer.fi"
    MBUILD="$OUT/mbuild"
    ( cd "$MT" && DESIGNREBUILD=1 DESIGNBUILD="$MBUILD" bash tools/design/eh6.sh "$OUT/mut_out" \
        res=1920x1080 accel=kvm tafel=nein lang=de mode=light uiscale=1 "extra=vfs nostart wigapp=/bin/explorer,--transfer-demo" \
        drehbuch="$OUT/dreh-shot.txt" ) > "$OUT/mut.log" 2>&1
    rm -rf "$MBUILD" "$MT"
    if [ -s "$OUT/mut_out/serial.txt" ]; then
        python3 -I "$ROOT/tools/exptransfer/check.py" visual mut "$OUT/mut_out" light green 0 "" > "$OUT/mut.checks" 2>&1
        if grep -q "^CHECK mut_graph_green fail" "$OUT/mut.checks"; then
            ok "counter-probe: graph without green fill caught (red)"
        else
            bad "counter-probe: graph check did not turn red ($(cat "$OUT/mut.checks"))"
        fi
    else
        bad "counter-probe guest did not boot"
        tail -n 10 "$OUT/mut.log"
    fi
fi

echo
echo "EXPTRANSFER: $pass passed, $fail failed"
[ "$fail" = 0 ]
