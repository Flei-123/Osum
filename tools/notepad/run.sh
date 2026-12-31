#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/jobs.sh
ROOT=$(pwd)
MODE=${1:-light}
SCALES=${NOTEPAD_SCALES:-1 2}
OUT=$(mktemp -d)
trap '[ -n "${NOTEPAD_KEEP:-}" ] && cp -r "$OUT" "$NOTEPAD_KEEP"; rm -rf "$OUT"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

use_scale() {
    local SCALE=$1
    case "$SCALE" in
        1) LIST0=180,518; LIST1=180,546; EDITWIN=540,700; SHELLWIN=90,700 ;;
        2) LIST0=360,613; LIST1=360,669; EDITWIN=1000,800; SHELLWIN=90,700 ;;
        *) echo "NOTEPAD: unsupported scale $SCALE"; exit 2 ;;
    esac
    sed -e "s/@LIST0@/$LIST0/" -e "s/@LIST1@/$LIST1/" -e "s/@EDITOR@/$EDITWIN/" -e "s/@TERM@/$SHELLWIN/" \
        "$ROOT/tools/notepad/script.txt" > "$2.script"
}

guest() {
    local tree=$1 out=$2 scale=$3 LIST0 LIST1 EDITWIN SHELLWIN
    use_scale "$scale" "$out"
    ( cd "$tree" && firnenv_prepare_old_tree . >/dev/null 2>&1
      DESIGNREBUILD=1 DESIGNBUILD="$out.build" bash tools/design/eh6.sh "$out" res=1920x1080 accel=kvm \
        mode="$MODE" uiscale="$scale" lang=en extra="wigapp=/bin/notepad" drehbuch="$out.script" moreprogs="dialogd notepad term" \
        "xfile=/etc/termdump=$OUT/termdump.flag" ) > "$out.log" 2>&1
    rm -rf "$out.build"
}

booted() { [ -s "$1/serial.txt" ] && grep -aq "notepad: ready" "$1/serial.txt"; }

verdicts() {
    python3 -I "$ROOT/tools/notepad/check.py" "$1/serial.txt" > "$1.checks" 2>&1
}

expect() {
    local line
    line=$(grep -a "^CHECK $2 " "$1.checks" | head -1)
    case "$3:$line" in
        ok:*" ok "*) ok "$2" ;;
        fail:*" fail "*) ok "counter-probe: $2 turns red" ;;
        *) bad "$2 -- expected $3, got: ${line:-missing}" ;;
    esac
}

# mutant <name> <scale> <file> <sed expression> <checks that must turn red>...: one tree and one guest each
mutant_guest() {
    local name=$1 scale=$2 file=$3 expr=$4
    local T="$OUT/mut-$name"
    mkdir -p "$T"
    tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$T" -xf -
    sed -i "$expr" "$T/$file"
    if cmp -s "$T/$file" "$ROOT/$file"; then : > "$OUT/m-$name.unchanged"
    else guest "$T" "$OUT/m-$name" "$scale"
    fi
    rm -rf "$T"
}

mutant_verdict() {
    local name=$1 c
    shift
    if [ -e "$OUT/m-$name.unchanged" ]; then bad "mutant $name: the sed expression changed nothing"
    elif booted "$OUT/m-$name"; then
        ok "mutant $name booted"
        verdicts "$OUT/m-$name"
        for c in "$@"; do expect "$OUT/m-$name" "$c" fail; done
    else bad "mutant $name did not run"
    fi
}

# the guests are independent: start them all, judge them in order
: > "$OUT/termdump.flag"
for scale in $SCALES; do
    guest_start guest "$ROOT" "$OUT/s$scale" "$scale"
done
if [ -z "${NOTEPAD_NOMUT:-}" ]; then
    guest_start mutant_guest noconfirm 1 kernel/user/notepad/npactions.fi \
        's/(status == svcrules.OK \&\& answer == dlgproto.ANSWER_OK)/(status == svcrules.OK)/'
    guest_start mutant_guest noautosave 1 kernel/user/notepad/npactions.fi \
        '/^fn pad_autosave/,/^}/ s/if !npdoc.pad_is_dirty() {/if true {/'
    guest_start mutant_guest norowh 2 kernel/user/notepad.fi '/table_row_height(npdoc.PAD_K_LIST/d'
fi
wait

for scale in $SCALES; do
    echo "== 1.$scale notepad in the guest (scale $scale): save, autosave, delete confirm, reopen =="
    if booted "$OUT/s$scale"; then
        ok "guest script ran"
        verdicts "$OUT/s$scale"
        while read -r _ name state note; do
            if [ "$state" = ok ]; then ok "$name"; else bad "$name -- $note"; fi
        done < "$OUT/s$scale.checks"
        [ "$(wc -l < "$OUT/s$scale.checks")" -ge 12 ] && ok "all check groups reported" || bad "check groups missing"
    else
        bad "guest run failed"; tail -n 12 "$OUT/s$scale.log"
    fi
done

if [ -z "${NOTEPAD_NOMUT:-}" ]; then
    echo
    echo "== 2. COUNTER-PROBES: mutated trees =="
    mutant_verdict noconfirm delete_cancel
    mutant_verdict noautosave autosave
    mutant_verdict norowh list_row_scaled
fi
echo "NOTEPAD: $pass passed, $fail failed"
[ "$fail" = 0 ]
