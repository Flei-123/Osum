#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
# KVM when the machine has it (the password check, PBKDF2, is slow under TCG)
[ -w /dev/kvm ] && export OSUM_ACCEL=kvm
OUT=${1:-$(mktemp -d)}
[ -n "${1:-}" ] || trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
hat()    { grep -qaF "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- '$2' missing"; }
hatnicht() { grep -qaF "$2" "$1" 2>/dev/null && bad "$3 -- '$2' present" || ok "$3"; }
num() { if [ -z "${2:-}" ]; then bad "$1: no number"; elif [ "$2" -"$3" "$4" ] 2>/dev/null; then ok "$1: $2"; else bad "$1: $2, expected $3 $4"; fi; }
B=tools/alltag/build.sh
PROGS="glogin theme sh echo ls cat"

echo on > "$OUT/uiblink"
python3 - "$OUT" <<'PY'
import binascii, hashlib, sys
d = sys.argv[1]
it, salt = 1024, bytes(range(8))
dk = hashlib.pbkdf2_hmac("sha256", b"geheim12", salt, it, 32)
rec = "$osum1$%d$%s$%s" % (it, binascii.hexlify(salt).decode(), binascii.hexlify(dk).decode())
open(d + "/shadow", "w").write("tester:%s:1000:0:99999:7:::\nroot:%s:0:0:99999:7:::\n" % (rec, rec))
open(d + "/passwd", "w").write("root:x:0:0:root:/root:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n")
PY
keys() { local m=""; for c in "$@"; do
    case "$c" in warte*) m="$m mon=warte\\ ${c#warte }";; *) m="$m mon=sendkey\\ $c mon=warte\\ ${KEYGAP:-1}";; esac; done; echo "$m"; }
run() { # name wait-seconds keys...
    local nm=$1 w=$2 blink="xfile=/etc/uiblink=$OUT/uiblink"; shift 2
    [ "${BLINK:-yes}" = no ] && blink=""
    eval bash "$B" "$OUT/$nm" kbd=yes uitrace=yes warten=$w bloecke=32768 \
        extra=\"wigapp=/bin/glogin wighalt=${HALT:-100}\" progs=\"$PROGS\" xfile=/etc/shadow="$OUT/shadow" $blink \
        passwdfile="$OUT/passwd" $(keys "$@") > "$OUT/$nm.log" 2>&1
}
foc() { grep -aoE 'focus id=[0-9]+ kind=[0-9]+' "$1" | sed 's/focus id=//; s/ kind=.*//' | tr '\n' ' '; }

echo "== tree + grid =="
run g1 12
S=$OUT/g1/serial.txt
hat "$S" "glogin: fUi scene tree" "the sign-in screen is a scene tree"
hat "$S" "glogin: ready n=1" "and it is ready (one account)"
num "first frame uptime line (ms)" "$(grep -aoE 'glogin: first up=[0-9]+' "$S" | head -1 | sed 's/.*=//')" gt 0
num "password fields" "$(grep -aoE 'glogin: rect id=[0-9]+ kind=4 ' "$S" | sort -u | wc -l)" eq 1
num "buttons (Anmelden, Anderer Benutzer, network, power)" "$(grep -aoE 'glogin: rect id=[0-9]+ kind=2 ' "$S" | sort -u | wc -l)" eq 4
CLOCK=$(grep -aoE 'glogin: rect id=10 kind=1 x=[0-9]+ y=[0-9]+' "$S" | head -1)
echo "$CLOCK" | awk -F'[ =]' '{ exit !($8 > 900 && $10 > 650) }' && ok "the clock is at the bottom right ($CLOCK)" || bad "clock position: '$CLOCK'"
R=$(python3 tools/design/messen.py "$OUT/g1" 2>/dev/null | grep -a 'raster/4' | grep -aoE '\([0-9]+%\)' | tr -dc '0-9')
[ -n "$R" ] && [ "$R" -ge 92 ] && ok "4-pixel grid: $R %" || bad "4-pixel grid: '${R}' %"
C=$(grep -ac 'wlib: caret vis=' "$S")
num "caret phase changes in the quiet run" "$C" ge 3

echo "== Tab chain =="
run g2 10 tab tab tab tab tab tab
F=$(foc "$OUT/g2/serial.txt" | tr -s ' ' | sed 's/^0 //')
# the focus line is written twice at the start (the second one is the
# "say again"), then once per Tab
echo "        focus order: $F"
case "$F" in
    "7 7 16 8 9 11 12 7 "*|"7 16 8 9 11 12 7 "*) ok "Tab chain: password, eye, sign in, other user, network, power, password";;
    *) bad "Tab chain: '$F'";;
esac

echo "== the eye =="
run g3 10 tab ret
hat "$OUT/g3/serial.txt" "eye id=7 shown=1 len=0" "Tab+Enter on the eye shows the text"
hatnicht "$OUT/g3/serial.txt" "glogin: signed in" "and does not sign anybody in"

echo "== wrong password, then the right one =="
run g4 10 x y z ret "warte 4" g e h e i m 1 2 ret
S=$OUT/g4/serial.txt
hat "$S" "glogin: rejected, name=tester" "wrong password: refused"
hat "$S" "glogin: signed in as tester" "right password: signed in as tester"
hat "$S" "glogin: uid=1000" "and the session runs as uid 1000"

echo "== the arrow keys walk through the password =="
run g11 10 g e h e i m 2 left 1 ret
hat "$OUT/g11/serial.txt" "glogin: signed in as tester" "a digit typed one step to the left lands before the last one"
run g12 10 e h e i m 1 2 home g ret
hat "$OUT/g12/serial.txt" "glogin: signed in as tester" "Home jumps to the first character"

echo "== a text wider than the field =="
long() { # name keys... -> the caret must be inside the field, nothing of it to the right
    local nm=$1; shift
    KEYGAP=0.15 BLINK=no run "$nm" 10 tab ret shift-tab $(printf 'k %.0s' $(seq 1 40)) "$@" "warte 2"
    python3 tools/loginscene/caret.py "$OUT/$nm/desktop.png" "$OUT/$nm/serial.txt"
}
P=$(long g13); echo "        after 40 characters: $P"
case "$P" in inside*right) ok "the caret stands at the right end, inside the field";; *) bad "caret after a long text: '$P'";; esac
P=$(long g14 home); echo "        after Home: $P"
case "$P" in inside*left) ok "Home scrolls back to the start";; *) bad "caret after Home: '$P'";; esac

echo "== counter-proof: only wrong passwords =="
run g5 10 x y z ret "warte 4" a b c ret
S=$OUT/g5/serial.txt
hat "$S" "glogin: rejected" "wrong passwords are refused"
hatnicht "$S" "glogin: signed in" "COUNTER-PROOF: nobody is signed in"

echo "== another user =="
run g6 10 tab tab tab ret t e s t e r ret g e h e i m 1 2 ret
S=$OUT/g6/serial.txt
hat "$S" "glogin: other user" "Anderer Benutzer: the name field comes out"
hat "$S" "glogin: signed in as tester" "name typed, password typed: signed in"

echo "== quick access =="
run g7 10 tab tab tab tab ret ret
S=$OUT/g7/serial.txt
hat "$S" "glogin: quick=1" "the network icon opens the network text"
hat "$S" "glogin: quick=0" "a second Enter closes it again"
hatnicht "$S" "glogin: power" "COUNTER-PROOF: nothing was switched off"

echo "== debug address under the network text =="
printf 'http://10.0.2.15:8765/\n' > "$OUT/dbgurl"
runip() { # name url-file-or-empty
    local nm=$1 u=$2 xf=""
    [ -n "$u" ] && xf="xfile=/run/dbgsrv.url=$u"
    eval bash "$B" "$OUT/$nm" kbd=yes uitrace=yes warten=10 bloecke=32768 \
        extra=\"wigapp=/bin/glogin wighalt=${HALT:-100} nic nip=10.0.2.15/24\" progs=\"$PROGS\" xdir=/run xfile=/etc/shadow="$OUT/shadow" xfile=/etc/uiblink="$OUT/uiblink" $xf \
        passwdfile="$OUT/passwd" $(keys tab tab tab tab ret) > "$OUT/$nm.log" 2>&1
}
runip g9 "$OUT/dbgurl"
S=$OUT/g9/serial.txt
hat "$S" "glogin: netaddr=10.0.2.15:8765" "with /run/dbgsrv.url the network card shows ip:port"
runip g10 ""
S=$OUT/g10/serial.txt
hat "$S" "glogin: netaddr=10.0.2.15" "COUNTER-PROOF: without the file the address is still shown"
hatnicht "$S" ":8765" "COUNTER-PROOF: no port shown without the file"

echo "== Shift+Tab goes back =="
run g8 10 tab tab shift-tab
F=$(foc "$OUT/g8/serial.txt" | tr -s ' ' | sed 's/^0 //')
echo "        focus order: $F"
case "$F" in
    "7 7 16 8 16 "|"7 16 8 16 ") ok "Tab, Tab, Shift+Tab: password, eye, sign in, back to eye";;
    *) bad "Shift+Tab chain: '$F'";;
esac

echo; echo "LOGINSCENE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
