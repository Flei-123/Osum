#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
PARTS=${*:-main hot de mut}
OUT=$(mktemp -d)
trap '[ -n "${DEVMGR_KEEP:-}" ] && cp -r "$OUT" "$DEVMGR_KEEP"; rm -rf "$OUT"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

POOLFILES=$(bash tools/devmgr/pool.sh "$OUT/pool") || { bad "driver pool build"; echo "DEVMGR: $pass passed, $fail failed"; exit 1; }

guest() {
    local tree=$1 out=$2 script=$3 lang=$4 qemu=$5
    ( cd "$tree" && firnenv_prepare_old_tree . >/dev/null 2>&1
      EH_MKFS_EXTRA="/proc/ $POOLFILES" EH_QEMU_EXTRA="$qemu" DESIGNREBUILD=1 DESIGNBUILD="$out.build" \
        bash tools/design/eh6.sh "$out" res=1920x1080 accel=kvm mode=light uiscale=1 "extra=vfs wigapp=/bin/devmgr" "lang=$lang" \
        "drehbuch=$ROOT/tools/devmgr/$script" moreprogs="dialogd devmgr drvctl drvfeed" ) > "$out.log" 2>&1
    rm -rf "$out.build"
    [ -s "$out/serial.txt" ] && grep -aq "devmgr: ready" "$out/serial.txt"
}

verdicts() {
    python3 -I "$ROOT/tools/devmgr/check.py" "$2" "$1/serial.txt" > "$1.checks" 2>&1
}

report() {
    while read -r _ cname cstate cnote; do
        if [ "$cstate" = ok ]; then ok "$cname"; else bad "$cname -- $cnote"; fi
    done < "$1.checks"
}

expect() {
    local line
    line=$(grep -a "^CHECK $2 " "$1.checks" | head -1)
    case "$line" in
        *" fail "*) ok "counter-probe: $2 turns red" ;;
        *) bad "counter-probe: $2 stayed green -- ${line:-missing}" ;;
    esac
}

scene() {
    local name=$1 script=$2 lang=$3 qemu=$4 min=$5
    echo "== scene $name =="
    if guest "$ROOT" "$OUT/$name" "$script" "$lang" "$qemu"; then
        ok "guest run $name"
        verdicts "$OUT/$name" "$name"
        report "$OUT/$name"
        [ "$(wc -l < "$OUT/$name.checks")" -ge "$min" ] && ok "$name: all check groups reported" || bad "$name: check groups missing"
    else
        bad "guest run $name failed"; tail -n 12 "$OUT/$name.log"
    fi
}

mutant() {
    case " ${DEVMGR_MUT:-nopoll nodatabase nobuiltin nocollapse} " in *" $1 "*) ;; *) return ;; esac
    local name=$1 scene=$2 script=$3 qemu=$4 file=$5 expr=$6
    shift 6
    local T="$OUT/mut-$name"
    mkdir -p "$T"
    tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$T" -xf -
    sed -i "$expr" "$T/$file"
    if cmp -s "$T/$file" "$ROOT/$file"; then bad "mutant $name: the sed expression changed nothing"; rm -rf "$T"; return; fi
    if guest "$T" "$OUT/m-$name" "$script" en "$qemu"; then
        ok "mutant $name booted"
        verdicts "$OUT/m-$name" "$scene"
        local c
        for c in "$@"; do expect "$OUT/m-$name" "$c"; done
    else
        bad "mutant $name did not run"
    fi
    rm -rf "$T"
}

EDU="-device edu"
case " $PARTS " in *" main "*) scene main main.txt en "$EDU" 21 ;; esac
case " $PARTS " in *" hot "*) scene hot hot.txt en "" 7 ;; esac
case " $PARTS " in *" de "*) scene de de.txt de "$EDU" 12 ;; esac
case " $PARTS " in *" mut "*)
    echo "== COUNTER-PROBES =="
    mutant nopoll hot hot.txt "" kernel/user/devmgr.fi 's/const POLL_TICKS: u64 = 50/const POLL_TICKS: u64 = 500000000/' \
        hot_plug_row_added hot_unplug_reported
    mutant nodatabase main main.txt "$EDU" kernel/user/hwids/hidfile.fi 's/hwdata\/pci\.ids/hwdata\/pci.idz/' \
        name_e1000_from_database name_vga_from_database
    mutant nobuiltin main main.txt "$EDU" kernel/user/devmgr/dmsel.fi 's/src_of(sel_dev) == hwp_devs.SRC_STORE/src_of(sel_dev) != hwp_devs.SRC_NONE/' \
        builtin_buttons_disabled
    mutant nocollapse main main.txt "$EDU" kernel/user/devmgr.fi 's/^        toggle_header(row, false)$/        last_sel_row = row/' \
        collapse_hides_children
    ;;
esac

echo "DEVMGR: $pass passed, $fail failed"
[ "$fail" = 0 ]
