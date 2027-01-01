#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/posixshimage/run.sh -- in the test image our own shell is /bin/sh: a musl program's system() and popen() work.
#   /root/jarvis/bin/heavy bash tools/posixshimage/run.sh
# The musl loader and the test program are gate extras (USBIMG_EXTRA); the system itself carries neither.
# Counter-proof: without the loader the same program must not run.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
cd "$(dirname "$0")/../.."
for t in musl-gcc qemu-system-x86_64 mcopy python3; do command -v "$t" >/dev/null 2>&1 || { echo "POSIXSH-IMAGE: $t missing, skipped"; exit 0; }; done
LIBC=$(readlink -f /lib/ld-musl-x86_64.so.1 2>/dev/null || true); [ -r "$LIBC" ] || LIBC=/usr/lib/x86_64-linux-musl/libc.so
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
musl-gcc -O1 -g0 -Wno-unused-result -o "$D/t_proc" tools/unterbau/t_proc.c -Itools/unterbau -ldl -lrt 2> "$D/cc.err" \
    || { head "$D/cc.err"; echo "POSIXSH-IMAGE: t_proc does not build"; exit 1; }

run() { # dir extra-specs
    mkdir -p "$1"
    USBIMG_EXTRA="$2" IMAGE_PROFILE=test bash tools/usbimg/build.sh "$1" > "$1/build.log" 2>&1 \
        || { bad "image build failed"; tail -5 "$1/build.log"; return 1; }
    python3 -I tools/posixshimage/console.py "$1/${BRAND_FILE}-usb.img" "$1" "/bin/sh -c 'echo AB'" \
        "/bin/sh -c 'exit 7'; echo rc=\$?" "/bin/t_proc" "echo @@DONE" > "$1/boot.log" 2>&1
    rm -f "$1/${BRAND_FILE}-usb.img" "$1/osum-usb.img" "$1/root.img"
}

run "$D/on" "/bin/t_proc=$D/t_proc /lib/ld-musl-x86_64.so.1=$LIBC" && {
    C=$D/on/console.txt
    grep -q '^AB' <(tr -d '\r' < "$C") && ok "sh -c 'echo AB' prints AB" || bad "sh -c 'echo AB' prints nothing"
    grep -q 'rc=7' "$C" && ok "sh -c 'exit 7' returns its status" || bad "status of sh -c is lost"
    grep -q 'T proc.system_exit_status PASS' "$C" && ok "proc.system_exit_status PASS" || bad "system() does not work"
    grep -q 'T proc.popen PASS' "$C" && ok "proc.popen PASS" || bad "popen() does not work"
}
run "$D/off" "/bin/t_proc=$D/t_proc" && {
    grep -q 'T proc.popen PASS' "$D/off/console.txt" && bad "counter-proof: popen passes without a loader" \
        || ok "counter-proof: without the musl loader the program does not run"
}
echo "POSIXSH-IMAGE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
