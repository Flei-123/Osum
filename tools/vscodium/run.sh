#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vscodium/run.sh [prep-workdir] -- VSCodium as a normal user on OrientOS: terminal pty, shell environment,
# window with an open folder, edit + save. Run prep.sh first.
#   /root/jarvis/bin/heavy bash tools/vscodium/run.sh /root/abbilder/vscodium-gate
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/vscodium
WD=${1:-${VSCODIUM_WD:-/root/abbilder/vscodium-gate}}
ENV_LIMIT_MS=10000
READY_WAIT_S=40
[ -r "$WD/spec.txt" ] || { echo "VSCODIUM: no $WD/spec.txt, run $HERE/prep.sh $WD"; exit 1; }
OUT=${VSCODIUM_OUT:-$(mktemp -d)}
mkdir -p "$OUT"
trap 'summary_guard; [ -n "${VSCODIUM_OUT:-}" ] || rm -rf "$OUT"' EXIT
. tools/lib/summary.sh
summary_begin VSCODIUM
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
SER=$OUT/ser.txt
seen() { grep -qaF -- "$1" "$SER" 2>/dev/null; }
check() { if seen "$1"; then ok "$2"; else bad "$2 -- '$1' missing"; fi; }
window_after_start() { awk '/VSC start up=/ { s = 1 } s && /wayd: window / { found = 1 } END { exit !found }' "$SER" 2>/dev/null; }

EXTRA="/etc/vsc-boot.sh=$HERE/guest/boot.sh@755 /etc/vsc-session.sh=$HERE/guest/session.sh@755 /etc/vsc-pty.js=$HERE/guest/pty.js@644 /etc/vsc-env.js=$HERE/guest/env.js@644" \
    SPEC=$WD/spec.txt GUI=1 DONE=FX-END DRIVE=ahci BLOCKS=3000000 INODES=40000 MEM=${MEM:-4096} SMP=${SMP:-4} TMO=${TMO:-600} \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus keylog script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" "$HERE/guest/start.sh" "$OUT" > "$OUT/run.log" 2>&1 &
RUNNER=$!

while kill -0 "$RUNNER" 2>/dev/null && ! window_after_start; do sleep 2; done
if window_after_start; then
    sleep "$READY_WAIT_S"
    python3 -I tools/linuxapps/sendkeys.py "$OUT/mon.sock" key ctrl-p wait 2 type a.txt wait 2 key ret wait 5 \
        key end wait 1 type ' saved' wait 2 key ctrl-s
fi
wait "$RUNNER"

check "VSC git ok" "git init, add and commit as a normal user"
check "VSC pty ok" "integrated terminal path: interactive bash in node-pty answers"
ms=$(sed -n 's/.*VSC env ok ms=\([0-9]*\).*/\1/p' "$SER" | head -1)
if [ -n "$ms" ] && [ "$ms" -lt "$ENV_LIMIT_MS" ]; then ok "shell environment resolved in $ms ms"; else bad "shell environment: $(grep -a 'VSC env' "$SER" | head -1)"; fi
if awk '/VSC negative done/ { exit seen } /wayd: window / { seen = 1 }' "$SER" 2>/dev/null; then
    ok "counter-proof: without a Wayland server there is no window"
else
    bad "counter-proof: a window appeared without a Wayland server"
fi
if window_after_start; then ok "VSCodium window is mapped"; else bad "no VSCodium window"; fi
check "VSC file=[hello|]" "counter-proof: before typing the file is unchanged"
check "VSC file=[hello saved|]" "file edited and saved from the editor"
check "VSC shell-env errors=0" "no shell-environment error in the VSCodium logs"
started=$(sed -n 's/.*VSC start up=\([0-9.]*\).*/\1/p' "$SER" | head -1)
mapped=$(awk '/VSC file=/ { split($0, a, "up="); last = a[2] + 0 } /wayd: window / && last { print last; exit }' "$SER" 2>/dev/null)
echo "  info  window mapped about $(awk -v a="${mapped:-0}" -v b="${started:-0}" 'BEGIN { printf "%.0f", a - b }') s after start"
echo "  info  $(grep -a 'VSC start up=' "$SER" | head -1 | sed 's/.*up=[0-9.]* //') before start, last: $(grep -a 'VSC file=' "$SER" | tail -1 | sed 's/.*up=[0-9.]* //')"
[ "$fail" -eq 0 ] || { grep -a 'VSC ' "$SER" | tail -15; tail -5 "$OUT/run.log"; }
summary_emit "$pass" "$fail"
