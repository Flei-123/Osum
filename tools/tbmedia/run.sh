#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/tbmedia/run.sh -- volume keys end to end: QEMU sendkey (PS/2 E0 30 / E0 2E / E0 20), and play/next/previous (E0 22 / 19 / 10) reach the shell -> kernel hotkey latch -> taskbar tbmedia -> mixer. heavy bash tools/tbmedia/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d)
trap '[ -n "${KEEP:-}" ] && cp -r "$D"/. "$KEEP"/; rm -rf "$D"' EXIT
pass=0
fail=0
ok() { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
no() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }
eq() { [ "$2" = "$3" ] && ok "$1: $3" || no "$1: got '$3' want '$2'"; }

cat > "$D/script.txt" <<'SCRIPT'
warteauf 'launcher: ready' || 90
warte 12
taste volumedown
warte 2
taste volumedown
warte 2
taste volumedown
warte 2
taste volumeup
warte 2
taste audiomute
warte 2
taste volumeup
warte 2
taste audiomute
warte 2
taste audiomute
warte 2
taste audioplay
warte 2
taste audionext
warte 2
taste audioprev
warte 3
SCRIPT

run_case() {
    local name=$1 sound=$2
    bash tools/design/eh6.sh "$D/$name" res=1280x800 accel=kvm ton="$sound" usb=nein lang=en tafel=nein drehbuch="$D/script.txt" > "$D/$name.log" 2>&1
    grep -a '^tbmedia: key=' "$D/$name/serial.txt" | tr -d '\r'
}

field() { sed -E "s/.*$1=([0-9]+).*/\1/" <<< "$2"; }

echo "== audio present: keys change the mixer"
mapfile -t L < <(run_case with ja)
eq "eight key actions logged" 8 "${#L[@]}"
v1=$(field vol "${L[0]}")
eq "volume down 1: key" 338 "$(field key "${L[0]}")"
eq "volume down 2" $((v1 - 2)) "$(field vol "${L[1]}")"
eq "volume down 3" $((v1 - 4)) "$(field vol "${L[2]}")"
eq "volume up" $((v1 - 2)) "$(field vol "${L[3]}")"
eq "mute on" 1 "$(field muted "${L[4]}")"
eq "mute keeps volume" $((v1 - 2)) "$(field vol "${L[4]}")"
eq "volume up lifts mute" 0 "$(field muted "${L[5]}")"
eq "volume up after mute" $((v1 - 0)) "$(field vol "${L[5]}")"
eq "mute on again" 1 "$(field muted "${L[6]}")"
eq "mute off" 0 "$(field muted "${L[7]}")"
# No player runs here, so the shell reports sent=0; that the three keys arrive at all is the point.
eq "transport keys" "340 341 342" "$(grep -a '^tbmedia: transport=' "$D/with/serial.txt" | sed -E 's/.*transport=([0-9]+).*/\1/' | tr '\n' ' ' | sed 's/ $//')"

echo "== counter-proof: no audio device, keys must not touch the mixer"
mapfile -t N < <(run_case without nein)
eq "no key action without audio" 0 "${#N[@]}"
grep -aq 'taskbar: klinke seq=' "$D/without/serial.txt" && ok "latch still saw the keys" || no "latch never saw the keys"

echo "TBMEDIA: $pass passed, $fail failed"
[ "$fail" = 0 ]
