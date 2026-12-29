#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# A cut-off download must never be reported as complete, by fetch or by wget. Both run on the host.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
export FIRNLIB=$PWD/lib
python3 -c 'import cryptography' 2>/dev/null || { echo "FETCHCUT: skipped, python3-cryptography missing"; exit 0; }
D=$(mktemp -d)
SRVPID=""
trap '[ -n "$SRVPID" ] && kill "$SRVPID" 2>/dev/null; rm -rf "$D"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

build() { # <source root> <binary>
    FIRNLIB=$1/lib "$FIRNC" --profile=app -o "$2" "$1/kernel/app/fetch.fi" > "$D/build.txt" 2>&1 \
        || { head -8 "$D/build.txt"; echo "FETCHCUT: fetch does not build"; exit 1; }
}
build "$PWD" "$D/fetch"
python3 -I tools/ota/mkcerts.py "$D/certs" ota.test 127.0.0.1 > "$D/certs.txt" 2>&1 || { cat "$D/certs.txt"; exit 1; }
python3 -I tools/fetchcut/server.py "$D/certs/srv.pem" "$D/certs/srv.key" > "$D/srv.txt" 2>&1 &
SRVPID=$!
for _ in $(seq 50); do grep -q PORTS "$D/srv.txt" 2>/dev/null && break; sleep 0.1; done
read -r _ HTTP HTTPS < "$D/srv.txt"

got() { # <binary> <url> -> exit code of fetch
    timeout 60 "$1" -r "$D/certs/ca.pem" -n ota.test -t 30 -o "$D/out" "$2" > "$D/fetch.txt" 2>&1
    echo $?
}
expect() { # <url> <exit code> <what>
    local rc
    rc=$(got "$D/fetch" "$1")
    [ "$rc" = "$2" ] && ok "$3" || bad "$3 (exit $rc, wanted $2)"
}
H=http://127.0.0.1:$HTTP
S=https://127.0.0.1:$HTTPS
expect "$H/length-fin"     0 "http, length, whole body"
expect "$H/length-short"   4 "http, length, half the body"
expect "$H/chunked-fin"    0 "http, chunked, whole body"
expect "$H/chunked-short"  4 "http, chunked, no last chunk"
expect "$H/close-fin"      0 "http, close-framed, clean FIN"
expect "$H/close-reset"    4 "http, close-framed, connection reset"
expect "$S/close-notify"   0 "https, close-framed, close_notify"
expect "$S/close-short"    4 "https, close-framed, cut without close_notify"
expect "$S/length-fin"     0 "https, length, whole body without close_notify"
expect "$S/length-short"   4 "https, length, half the body"

# Counter-proof: without the cut mark the same cut-off bodies pass as complete.
mkdir -p "$D/mutant/kernel"
cp -r kernel/app "$D/mutant/kernel/"
cp -r lib "$D/mutant/"
sed -i 's|return !(\*f)\.cut$|return true|' "$D/mutant/lib/httpget/httpframe.fi"
build "$D/mutant" "$D/fetch.mutant"
for url in "$H/close-reset" "$S/close-short"; do
    rc=$(got "$D/fetch.mutant" "$url")
    [ "$rc" = 0 ] && ok "counter-proof: unmarked cut passes (${url##*/})" || bad "counter-proof ${url##*/} (exit $rc)"
done
# wget speaks the same system call numbers; its crt only has to pass the Linux stack as the argument block.
build_wget() { # <user source dir> <binary>
    OSUM_PROG_CACHE=0 USRC=$1 bash tools/sync/build.sh "$D/wb" 0 wget > "$D/wget.txt" 2>&1 \
        || { tail -8 "$D/wget.txt"; echo "FETCHCUT: wget does not build"; exit 1; }
    sed 's|xorq %rbp, %rbp.*|movq %rsp, %rdi|' kernel/user/crt.s > "$D/hostcrt.s"
    as --64 -o "$D/hostcrt.o" "$D/hostcrt.s" \
        && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$2" "$D/hostcrt.o" "$D/wb/wget.o" \
        || { echo "FETCHCUT: wget does not link for the host"; exit 1; }
}
wget_expect() { # <binary> <path> <exit code> <what>
    local rc=0
    timeout 60 "$1" -q "$H/$2" > "$D/wget.out" 2>&1 || rc=$?
    [ "$rc" = "$3" ] && ok "$4" || bad "$4 (exit $rc, wanted $3)"
}
build_wget kernel/user "$D/wget"
wget_expect "$D/wget" length-fin    0 "wget, length, whole body"
wget_expect "$D/wget" length-short  1 "wget, length, half the body"
wget_expect "$D/wget" chunked-fin   0 "wget, chunked, whole body"
wget_expect "$D/wget" chunked-short 1 "wget, chunked, no last chunk"
wget_expect "$D/wget" close-fin     0 "wget, close-framed, clean FIN"
wget_expect "$D/wget" close-reset   1 "wget, close-framed, connection reset"
# imports resolve next to the importing file first, so the mutant module travels with a copy of the sources
cp -r kernel/user "$D/muser"
cp -r "$D/mutant/lib/httpget" "$D/muser/"
build_wget "$D/muser" "$D/wget.mutant"
wget_expect "$D/wget.mutant" close-reset 0 "counter-proof: wget takes the unmarked cut as whole"
echo "FETCHCUT: $pass passed, $fail failed"
[ "$fail" = 0 ]
[ "$fail" -eq 0 ]
