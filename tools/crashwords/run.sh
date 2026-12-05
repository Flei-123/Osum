#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   bash tools/crashwords/run.sh <usbimg build dir with osboot-disk.cfg>
# Every desktop boot entry (installed disk menu) and every entry the installers write carries `crashhalt`,
# so a kernel panic leaves the panic picture up instead of ending in silence. Counter-proof: a menu with the
# word stripped is rejected.
set -uo pipefail
cd "$(dirname "$0")/../.."
BAU=${1:?build dir with osboot-disk.cfg}
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

desktop_entries_without_word() { # cfg file
    awk '/^cmdline /{ if ($0 ~ / wm / && $0 !~ / crashhalt( |$)/) n++ } END { print n+0 }' "$1"
}

n=$(desktop_entries_without_word "$BAU/osboot-disk.cfg")
[ "$n" = 0 ] && ok "installed disk menu: every desktop entry has crashhalt" || bad "$n desktop entries lack crashhalt"
grep -q '^cmdline .* crashrestart' "$BAU/osboot-disk.cfg" && ok "installed disk menu: default entry restarts after a panic" || bad "no crashrestart in the disk menu"

D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
sed 's/ crashhalt//' "$BAU/osboot-disk.cfg" > "$D/stripped.cfg"
n=$(desktop_entries_without_word "$D/stripped.cfg")
[ "$n" != 0 ] && ok "counter-proof: stripped menu is rejected ($n entries)" || bad "counter-proof: stripped menu passed"

for name in s_cmd_cli s_cmd_installer; do
    grep -a "static mut $name:" kernel/user/bootcfg.fi | grep -q " crashhalt" && ok "bootcfg.fi $name has crashhalt" || bad "bootcfg.fi $name lacks crashhalt"
done
echo "CRASHWORDS: $pass ok, $fail fail"
[ "$fail" = 0 ]
