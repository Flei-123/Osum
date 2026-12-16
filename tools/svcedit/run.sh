#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
MODE=${1:-light}
SCALE=${SVCEDIT_SCALE:-1}
OUT=$(mktemp -d)
trap '[ -n "${SVCEDIT_KEEP:-}" ] && cp -r "$OUT" "$SVCEDIT_KEEP"; rm -rf "$OUT"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

guest() {
    local tree=$1 out=$2
    ( cd "$tree" && firnenv_prepare_old_tree . >/dev/null 2>&1
      DESIGNREBUILD=1 DESIGNBUILD="$out.build" bash tools/design/eh6.sh "$out" res=1920x1080 accel=kvm \
        mode="$MODE" uiscale="$SCALE" "extra=vfs wigapp=/bin/svcedit" lang=en drehbuch="$ROOT/tools/svcedit/script.txt" moreprogs="dialogd svcedit" ) > "$out.log" 2>&1
    rm -rf "$out.build"
    [ -s "$out/serial.txt" ] && grep -aq "svcedit: ready" "$out/serial.txt"
}

verdicts() {
    python3 -I "$ROOT/tools/svcedit/check.py" "$1/serial.txt" > "$1.checks" 2>&1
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

echo "== 1. svcedit in the guest (scale $SCALE): save, confirm, new, open =="
if guest "$ROOT" "$OUT/main"; then
    ok "guest script ran"
    verdicts "$OUT/main"
    while read -r _ name state note; do
        if [ "$state" = ok ]; then ok "$name"; else bad "$name -- $note"; fi
    done < "$OUT/main.checks"
    [ "$(wc -l < "$OUT/main.checks")" -ge 14 ] && ok "all check groups reported" || bad "check groups missing"
else
    bad "guest run failed"; tail -n 12 "$OUT/main.log"
fi

[ -n "${SVCEDIT_NOMUT:-}" ] && { echo "SVCEDIT: $pass passed, $fail failed"; [ "$fail" = 0 ]; exit; }
echo
echo "== 2. COUNTER-PROBES: mutated trees =="
mutant() {
    local name=$1 file=$2 expr=$3
    shift 3
    local T="$OUT/mut-$name"
    mkdir -p "$T"
    tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$T" -xf -
    sed -i "$expr" "$T/$file"
    if cmp -s "$T/$file" "$ROOT/$file"; then bad "mutant $name: the sed expression changed nothing"; rm -rf "$T"; return; fi
    if guest "$T" "$OUT/m-$name"; then
        ok "mutant $name booted"
        verdicts "$OUT/m-$name"
        local c
        for c in "$@"; do expect "$OUT/m-$name" "$c" fail; done
    else
        bad "mutant $name did not run"
    fi
    rm -rf "$T"
}
mutant noconfirm kernel/user/svcedit/sefiles.fi 's/if !sedoc.dirty() {/if true {/' \
    confirm_cancel confirm_accept
mutant nopicksave kernel/user/svcedit/sefiles.fi 's/svcosum.pick_save(/svcosum.file_save(/' \
    picker_saved
mutant nopickopen kernel/user/svcedit/sefiles.fi 's/svcosum.pick_open(/svcosum.file_open(/' \
    picker_opened
mutant stickydirty kernel/user/svcedit/sefiles.fi '/^fn apply_save/,/^}/ s/sedoc.mark_clean()//' \
    saved_clean

echo "SVCEDIT: $pass passed, $fail failed"
[ "$fail" = 0 ]
