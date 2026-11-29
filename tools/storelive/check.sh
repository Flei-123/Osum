#!/usr/bin/env bash
# usage: tools/storelive/check.sh <scenario> <guest-log>
set -uo pipefail
SCEN=${1:?scenario}
LOG=${2:?log}
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -aqF -- "$1" "$LOG" && ok "$2" || bad "$2 -- '$1' missing"; }
part() { awk -v a="==$1==" -v b="==$2==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$LOG" | grep -av '^fetch:'; }

has "==FERTIG==" "guest finished"
part L0 L1 | grep -aq "phase=done" && ok "live catalog refresh: phase=done" || bad "live catalog refresh did not finish"
part L1 B0 | grep -aq "^item=$SCEN|" && ok "$SCEN is in the live package list" || bad "$SCEN is not in the live package list"
part L1 B0 | grep -aq "^count=[1-9]" && ok "the live list has items" || bad "empty live list"
case "$SCEN" in
    certus|firefox)
        part I0 I1 | grep -aq "phase=done" && part I0 I1 | grep -aq "msg=installiert" && ok "install $SCEN: done" || bad "install $SCEN did not finish"
        part I1 FERTIG | grep -aq "^item=$SCEN|[^|]*|[0-9]*|aktuell|" && ok "$SCEN shows as up to date after the install" || bad "$SCEN state after the install"
        part I1 FERTIG | grep -aq "^  $SCEN -> " && ok "$SCEN is in opk list" || bad "$SCEN missing in opk list"
        ;;
esac
case "$SCEN" in
    certus)
        part I1 FERTIG | grep -aq "^version=0.79.0" && ok "the old base bundle was replaced (INFO version 0.79.0)" || bad "INFO still old"
        ;;
esac
grep -aiqE 'panic|kernel fault|page fault' "$LOG" && bad "fault on the serial line" || ok "no fault"
echo "STORELIVE-CHECK: $pass passed, $fail failed"
[ "$fail" = 0 ]
