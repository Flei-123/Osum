#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingseffect/run.sh -- every setting has a reader, and survives a reboot.
#
#   bash tools/settingseffect/run.sh              static half (seconds) + mutants
#   SETEFFECT_REBOOT=1 bash tools/settingseffect/run.sh   also the QEMU reboot cycle (tools/setpersist/run.sh)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin SETTINGSEFFECT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT

verdict() { # <root> -> the check.py output; sets $failed
    python3 -I tools/settingseffect/check.py "$1" > "$TMPD/out.txt" 2>&1
    failed=$(sed -n 's/^SETEFFECT-COUNT [0-9]* \([0-9]*\)$/\1/p' "$TMPD/out.txt")
}

# mutant tree: only the files check.py reads, so the copy is tiny
copy_inputs() { # <dest>
    mkdir -p "$1"
    { echo etc/settings.schema; echo tools/settingseffect/consumers.tsv
      echo kernel/user/settings/setbuild.fi; echo kernel/user/taskbar/tbsconf.fi; echo kernel/user/taskbar.fi
      grep -v '^#' tools/settingseffect/consumers.tsv | cut -f3 | tr ',' '\n'
    } | sort -u | while read -r f; do mkdir -p "$1/$(dirname "$f")"; cp "$f" "$1/$f"; done
}

echo "== 1. every setting has a reader that exists =="
verdict .
grep -a '^  FAIL' "$TMPD/out.txt"
total=$(sed -n 's/^SETEFFECT-COUNT \([0-9]*\) .*/\1/p' "$TMPD/out.txt")
[ "${total:-0}" -ge 60 ] && ok "the schema yields $total checked settings" || bad "too few settings checked: ${total:-0}"
[ "${failed:-1}" = 0 ] && ok "all settings are read by a program, the taskbar notices every conf change" || bad "$failed settings without a working reader"

echo "== 2. counter-probes: a missing reader must turn the check red =="
mutant() { # <label> <file> <sed-expr>
    local m="$TMPD/m-$1"
    copy_inputs "$m"
    sed -i "$3" "$m/$2"
    if cmp -s "$m/$2" "$2"; then bad "$1: mutant changed nothing"; return; fi
    verdict "$m"
    [ "${failed:-0}" -ge 1 ] && ok "$1: red ($failed)" || bad "$1: stayed green"
}
mutant power-reader lib/power/policy.fi 's/lid_bat/lid_x/g'
mutant touchpad-reader kernel/drv/hid/tpcfg.fi 's/draglock/dragxxxx/g'
mutant taskbar-digest kernel/user/taskbar.fi 's/tbsconf\.digest()/0/g'
mutant taskbar-parse kernel/user/taskbar/tbsconf.fi 's/"align\\0/"alignx\\0/'
M="$TMPD/m-newkey"; copy_inputs "$M"
printf 'setting demo.nothing bool - harmless "no reader"\n  default false\n  store /etc/demo.conf nothing\n' >> "$M/etc/settings.schema"
verdict "$M"; [ "${failed:-0}" -ge 1 ] && ok "a new key without a reader: red" || bad "a new key without a reader stayed green"

if [ "${SETEFFECT_REBOOT:-0}" = 1 ]; then
    echo "== 3. set -> reboot -> read back (tools/setpersist) =="
    if bash tools/setpersist/run.sh > "$TMPD/persist.txt" 2>&1 && grep -qa '^SETPERSIST: .* 0 failed' "$TMPD/persist.txt"; then
        ok "every key survives the reboot"
    else
        bad "setpersist is red"; grep -a 'FAIL' "$TMPD/persist.txt" | head -5
    fi
fi
summary_emit "$pass" "$fail" 7
