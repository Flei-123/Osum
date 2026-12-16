#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fuidefault/run.sh -- fUi default/cancel keys: Enter in a single-line entry fires the default key, Esc the cancel key,
# Enter in a multi-line field is a line break. Runtime part: /bin/fdeftest driven through QMP (drive.py).
# Static part: every converted dialog registers its default key (the Wi-Fi password field of the control center and of
# Settings, glogin, oobe, mail setup, welcome). COUNTER-PROOF: a tree where Enter ignores the default key.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${1:-}" "$OUT"
mkdir -p "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

echo "== 1. every converted dialog registers its default key =="
check_default() { # file pattern label
    grep -q "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing in $1"
}
# The Wi-Fi password body is shared (netexpand): it sets the default key, each host maps its own key into the slot.
check_default kernel/user/netexpand/netexpand.fi 'set_default_key(keys\[(SLOT_CONNECT) as usize\])' "shared Wi-Fi tile: Enter fires the connect slot"
check_default kernel/user/qsnet/qsnpanel.fi 'set_key(netexpand.SLOT_CONNECT, qsnbase.K_CONNECT)' "control center Wi-Fi password: Enter connects"
check_default kernel/user/settings/setwifiexp.fi 'set_key(netexpand.SLOT_CONNECT, setids.K_WCO)' "Settings Wi-Fi password: Enter connects"
check_default kernel/user/glogin.fi 'set_default_key(E_AN)' "glogin: Enter signs in"
check_default kernel/user/oobe.fi 'set_default_key(K_DONE)' "oobe: Enter finishes"
check_default kernel/user/mail.fi 'set_default_key(K_GO)' "mail setup: Enter connects"
check_default kernel/user/welcome_pages.fi 'set_default_key(K_CONNECT)' "welcome Wi-Fi: Enter connects"
check_default kernel/user/runbox.fi 'set_cancel_key(K_CANCEL)' "run box: Esc cancels"

command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "FUIDEFAULT: skipped runtime part, no qemu"; echo "== FUIDEFAULT: $pass green, $fail red =="; [ "$fail" -eq 0 ]; exit; }

run_tree() { # tree out
    mkdir -p "$2"
    ( cd "$1" && ALLTAGBUILD="$2.build" bash tools/alltag/build.sh "$2" progs="desktop taskbar fdeftest sh echo ls cat" kbd=no warten=1 \
        extra="modfs osum wmshell wmdauer usb hidgen wigapp=/bin/fdeftest" hold=no waitfor="fdeftest: ready" \
        qemu="-device qemu-xhci -device usb-kbd -device usb-tablet -qmp unix:$2/qmp.sock,server,nowait" \
        hook="python3 $ROOT/tools/fuidefault/drive.py $2/qmp.sock $2/serial.txt $2" ) > "$2.log" 2>&1
}
fact() { sed -n "s/^$2=//p" "$1/facts.txt" 2>/dev/null | tail -1; }

echo "== 2. this tree =="
run_tree "$ROOT" "$OUT/new" || true
N="$OUT/new"
[ -s "$N/facts.txt" ] || { bad "driver wrote no facts.txt"; tail -15 "$N.log"; echo "== FUIDEFAULT: $pass green, $fail red =="; exit 1; }
[ "$(fact $N enter_default)" = 1 ] && ok "Enter in the entry fires the default key" || bad "Enter in the entry did not fire the default key"
[ "$(fact $N esc_cancel)" = 1 ] && ok "Esc fires the cancel key" || bad "Esc did not fire the cancel key"
[ "$(fact $N memo_b)" = 1 ] && ok "Enter in the memo is a line break (3 characters, no default key)" || bad "memo: Enter did not insert a line break"
grep -qa 'fdeftest: key ok' <(sed -n '/memo_len=1/,$p' "$N/serial.txt") && bad "Enter in the memo fired the default key" || ok "memo Enter did not fire the default key"

echo "== 3. COUNTER-PROOF: Enter ignores the default key =="
MUT="$OUT/mutant"
if git worktree add -q --detach "$MUT" HEAD > /dev/null 2>&1 \
    && sed -i 's/hit = fsdefault.enter_target(fsbase.S.s_ekey\[(fslot) as usize\])/hit = fsbase.S.s_ekey[(fslot) as usize]/' "$MUT/kernel/user/fuiscene/fsrun.fi" \
    && ! git -C "$MUT" diff --quiet; then
    run_tree "$MUT" "$OUT/old" || true
    [ "$(fact "$OUT/old" enter_default)" = 0 ] && ok "mutant: Enter does not fire the default key" || bad "mutant: Enter still fires the default key"
else
    bad "COUNTER-PROOF: could not build the mutant tree"
fi
git worktree remove --force "$MUT" > /dev/null 2>&1
echo
echo "== FUIDEFAULT: $pass green, $fail red =="
[ "$fail" -eq 0 ]
