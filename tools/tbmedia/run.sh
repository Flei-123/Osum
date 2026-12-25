#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/tbmedia/run.sh -- volume keys end to end: QEMU sendkey (PS/2 E0 30 / E0 2E / E0 20), and play/next/previous (E0 22 / 19 / 10) reach the shell -> kernel hotkey latch -> taskbar tbmedia -> mixer. A three finger swipe on the synthetic Surface touchpad takes the same way, one volume key press per distance step. heavy bash tools/tbmedia/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d)
trap '[ -n "${KEEP:-}" ] && cp -r "$D"/. "$KEEP"/; rm -rf "$D"' EXIT
pass=0
fail=0
# 1.2 s minus the 0.3 s repeat delay at 30 repeats/s and 2 % each = about 54 %; a card polled every 200 ms draws 6 times.
HOLD_MIN_DROP=40
HOLD_MIN_DRAWS=15
# The swipe of ec_pad.py `volswipe` is about 16 steps down and 11 back up, 2 % each, and ends below 100 % so nothing clamps; a one-shot swipe changed 2 %.
SWIPE_MIN_FALL=24
SWIPE_MIN_RISE=16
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
taste volumedown
warte 4
taste_halten volumedown 1200
warte 4
SCRIPT

run_case() {
    local name=$1 sound=$2
    bash tools/design/eh6.sh "$D/$name" res=1280x800 accel=kvm ton="$sound" usb=nein lang=en tafel=nein drehbuch="$D/script.txt" > "$D/$name.log" 2>&1
    grep -a '^tbmedia: key=' "$D/$name/serial.txt" | tr -d '\r'
}

run_swipe_case() {
    local out="$D/swipe" sock="$D/ec.sock" i=0
    # The Escape starts the swipe. The guest reads the emulated UART slowly, so wait for the turn, not for a fixed time.
    cat > "$D/swipe.txt" <<'SCRIPT'
warteauf 'launcher: ready' || 90
warte 12
taste esc
warteauf 'tbmedia: key=337' || 90
warte 20
SCRIPT
    printf 'gestures=true\n' > "$D/mouse.conf"
    printf 'swipe3=3\n' > "$D/touchpad.conf"
    mkdir -p "$out"
    python3 -I tools/padtap/ec_pad.py "$sock" "$out/serial.txt" volswipe &
    while [ ! -S "$sock" ] && [ "$i" -lt 50 ]; do sleep 0.1; i=$((i+1)); done
    EH_ETC_EXTRA="/etc/mouse.conf=$D/mouse.conf@0644 /etc/touchpad.conf=$D/touchpad.conf@0644" \
    EH_QEMU_EXTRA="-chardev socket,id=ec,path=$sock,server=off -device pci-serial,chardev=ec" \
    bash tools/design/eh6.sh "$out" res=1280x800 accel=kvm ton=ja usb=nein lang=en tafel=nein extra="samsim hidgest" drehbuch="$D/swipe.txt" > "$D/swipe.log" 2>&1
    kill $(jobs -p) 2>/dev/null
    grep -a '^tbmedia: key=' "$out/serial.txt" | tr -d '\r'
}

field() { sed -E "s/.*$1=([0-9]+).*/\1/" <<< "$2"; }

echo "== audio present: keys change the mixer"
mapfile -t L < <(run_case with ja)
[ "${#L[@]}" -ge 9 ] && ok "key actions logged" || no "only ${#L[@]} key actions logged"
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

echo "== a held key: every repeat counts, the card follows, one store at the end"
mapfile -t S < <(tr -d '\r' < "$D/with/serial.txt" | sed -nE 's/^tbmedia: stored vol=([0-9]+).*/\1/p' | tail -2)
fell=$(( ${S[0]:-0} - ${S[1]:-0} ))
[ "$fell" -ge "$HOLD_MIN_DROP" ] && ok "holding 1.2 s lowers the volume by $fell" || no "holding 1.2 s lowers the volume only by $fell (want >= $HOLD_MIN_DROP)"
draws=$(tr -d '\r' < "$D/with/serial.txt" | sed -nE 's/^taskbar: osd draws=([0-9]+).*/\1/p' | tail -1)
[ "${draws:-0}" -ge "$HOLD_MIN_DRAWS" ] && ok "the volume card was drawn $draws times" || no "the volume card was drawn ${draws:-0} times (want >= $HOLD_MIN_DRAWS)"

echo "== one three finger swipe: the volume follows the finger distance, down and back up"
mapfile -t W < <(run_swipe_case)
low=101; high_after=0
for line in "${W[@]}"; do
    v=$(field vol "$line")
    if [ "$v" -lt "$low" ]; then low=$v; high_after=$v; elif [ "$v" -gt "$high_after" ]; then high_after=$v; fi
done
first=$(field vol "${W[0]:-vol=0}")
[ $((first - low)) -ge "$SWIPE_MIN_FALL" ] && ok "swipe down lowers the volume by $((first - low + 2))" || no "swipe down lowered from $first only to $low"
[ $((high_after - low)) -ge "$SWIPE_MIN_RISE" ] && ok "moving back up in the same touch raises it by $((high_after - low))" || no "moving back up raised only from $low to $high_after"

echo "== counter-proof: no audio device, keys must not touch the mixer"
mapfile -t N < <(run_case without nein)
eq "no key action without audio" 0 "${#N[@]}"
grep -aq 'taskbar: klinke seq=' "$D/without/serial.txt" && ok "latch still saw the keys" || no "latch never saw the keys"

echo "TBMEDIA: $pass passed, $fail failed"
[ "$fail" = 0 ]
