#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/keylog/run.sh -- no typed key reaches a log unless a gate asks for it (passwords are typed on that keyboard).
#   1. only drv/hid/keylog.fi names keys in kernel output
#   2. test kernel without the boot word -> no key line; with `keylog` -> the keys (counter-proof)
#   3. shipped (--product) kernel: no key line even with `keylog`, and no logging code inside
set -uo pipefail
OSUM_ACCEL_STILL=${OSUM_ACCEL_STILL:-0} . "$(dirname "${BASH_SOURCE[0]}")/../lib/qemu.sh"   # $QEMU_X86
cd "$(dirname "$0")/../.."
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }
MARKER=osum-keylog-test-build

strays=$(grep -rnE '"(key: |kbd: alt c=|wm: plugkey)' kernel/drv kernel/ui kernel/crypto | grep -v '^kernel/drv/hid/keylog\.fi:' || true)
[ -z "$strays" ] && ok "key lines come from keylog.fi only" || bad "key output outside keylog.fi: $strays"

./tools/build-kernel.sh "$W/test.mb" > "$W/test.log" 2>&1 || { tail -5 "$W/test.log"; echo "KEYLOG: build failed"; exit 1; }
./tools/build-kernel.sh "$W/ship.mb" --product > "$W/ship.log" 2>&1 || { tail -5 "$W/ship.log"; echo "KEYLOG: build failed"; exit 1; }

type_keys() { # kernel name extra-word
    local out=$W/$2.ser
    timeout 90 $QEMU_X86 -kernel "$1" -m 128 -append "noring3 nosched noproc nofs $3" \
        -serial "file:$out" -display none -no-reboot -monitor "unix:$W/$2.mon,server,nowait" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1 &
    local pid=$!
    for _ in $(seq 1 300); do grep -qa 'kbd: ready' "$out" 2>/dev/null && break; sleep 0.2; done
    python3 -I - "$W/$2.mon" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
time.sleep(0.3)
for key in "firn":
    s.sendall(("sendkey %s\n" % key).encode())
    time.sleep(0.25)
s.close()
PY
    wait "$pid" 2>/dev/null
}
lines() { grep -ac '^key: ' "$W/$1.ser"; }
typed() { grep -qa '^kbd: firn' "$W/$1.ser"; }

type_keys "$W/test.mb" plain ""
type_keys "$W/test.mb" asked keylog
type_keys "$W/ship.mb" shipped keylog
for n in plain asked shipped; do typed "$n" && ok "$n: the four keys arrived" || bad "$n: the keys did not arrive"; done
[ "$(lines plain)" = 0 ] && ok "normal boot: no key line" || bad "normal boot wrote $(lines plain) key lines"
[ "$(lines asked)" = 4 ] && ok "counter-proof: the boot word keylog writes the 4 keys" || bad "keylog boot wrote $(lines asked) key lines"
[ "$(lines shipped)" = 0 ] && ok "shipped kernel: keylog cannot be switched on" || bad "shipped kernel wrote $(lines shipped) key lines"
grep -qa "$MARKER" "$W/test.mb" && ok "counter-proof: the test kernel carries the marker" || bad "marker missing in the test kernel"
grep -qa "$MARKER" "$W/ship.mb" && bad "the shipped kernel contains the key log" || ok "shipped kernel: no key log inside"
echo "KEYLOG: $pass passed, $fail failed"
[ "$fail" = 0 ]
