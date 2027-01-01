#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/imageforeign/run.sh -- r162: the system image carries no foreign command line program.
# The check itself runs inside every image build (tools/usbimg/foreign_check.py); this gate proves it is wired in,
# that it refuses what an image once carried (counter-proofs) and that the licence registry names no such program.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
mkdir -p "$D/build" "$D/outside"
touch "$D/build/sh.elf" "$D/build/busybox" "$D/outside/tool"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
check() { printf '%s\n' "$1" | python3 -I tools/usbimg/foreign_check.py "$D/build" "$PWD" 2> "$D/err"; }

wired=$(awk '/foreign_check\.py "\$OUT"/ && !at { at = NR } /ARGS\+=\(\$USBIMG_EXTRA\)/ { extra = NR }
             END { if (at && extra && at < extra) print "yes" }' tools/usbimg/build.sh)
[ "$wired" = yes ] && ok "build.sh runs the check before the gate extras" || bad "build.sh does not run the check"

own="/bin/ /bin/sh=$D/build/sh.elf@0755 /bin/files@/bin/explorer /bin/hwsnap=$PWD/assets/scripts/hwsnap.sh@0755:0:0 /etc/ssl/cert.pem@/etc/ssl/roots.pem"
check "${own// /$'\n'}" && ok "our own programs and scripts pass" || bad "own programs refused: $(head -3 "$D/err")"

refuse() { # spec label
    if check "$1"; then bad "counter-proof: $2 passes"; else ok "counter-proof: $2 is refused"; fi
}
refuse "/bin/busybox=$D/build/busybox" "BusyBox, even staged into the build directory"
refuse "/bin/curl=$D/build/sh.elf" "curl"
refuse "/usr/bin/python3=$D/build/sh.elf" "Python"
refuse "/bin/python3->/usr/bin/python3" "a symlink to Python"
refuse "/bin/git=$D/build/sh.elf" "git"
refuse "/libexec/git-core/git-remote-http=$D/build/sh.elf" "a git helper"
refuse "/bin/tcc=$D/build/sh.elf" "tcc"
refuse "/bin/make=$D/build/sh.elf" "make"
refuse "/bin/strace=$D/build/sh.elf" "strace"
refuse "/bin/sh=$D/outside/tool" "a program that was not built here"
refuse "/lib/ld-musl-x86_64.so.1=$D/build/sh.elf" "a foreign C loader"

# The registry may not offer a command line program to the system image either (minimp3 is code inside certus).
listed=$(awk -F'|' '!/^#/ && $5 ~ /public|personal/ && $6 ~ /(^|,)\/(usr\/)?s?bin\/|\/libexec\// && $1 !~ /^(osum|certus|minimp3)/ { print $1 }' licenses/registry.txt)
[ -z "$listed" ] && ok "licence registry: no foreign program for the system image" || bad "registry still offers: $listed"

echo "IMAGEFOREIGN: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
