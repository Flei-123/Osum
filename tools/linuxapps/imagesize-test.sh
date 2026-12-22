#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/imagesize-test.sh -- self-test of imagesize.py, and that run.sh sizes its image with it.
set -uo pipefail
cd "$(dirname "$0")"
. ../lib/summary.sh
summary_begin IMAGESIZE
T=$(mktemp -d); trap 'rm -rf "$T"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
dd if=/dev/null of="$T/big" bs=1M seek=700 status=none # sparse, costs no disk
printf '/usr/@755\n/usr/big=%s@644\n/bin/sh->busybox\n' "$T/big" > "$T/spec"
blocks() { python3 -I ./imagesize.py "$T/spec" "$@"; }

[[ $(blocks 9000000) == 9000000 ]] && ok "a floor that is large enough stays" || bad "floor not kept"
grown=$(blocks 1200000)
(( grown * 512 > (700 + 128) * 1024 * 1024 )) && ok "content over the floor grows the image ($grown blocks)" \
    || bad "image of $grown blocks cannot hold 700 MiB plus runtime space"
extra=$(blocks 1200000 "/opt/extra=$T/big@755")
(( extra > grown )) && ok "entries given on the command line count too" || bad "extra entry ignored"
grep -q 'imagesize\.py' run.sh && ok "run.sh sizes the image with it" || bad "run.sh uses a fixed image size again"

summary_emit "$pass" "$fail" 4
