#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpudesk/replay.sh -- the GPU compositor's frame against the kernel's own screen.
#
#   bash tools/gpudesk/replay.sh        (start it through /root/jarvis/bin/heavy)
#
# QEMU boots the desktop with `/bin/wmd dumpshown=N`, which writes the input of one cycle and the screen to the console.
# replay.fi composes that input with the modules gpudesk runs on the device, on the host's Vulkan driver, and
# replay_diff.py compares the two pictures. Counter-proofs replay the same dump with a broken shader.
# REPLAY_KEEP=<folder> keeps the dump and the pictures; REPLAY_DUMP=<serial log> replays one without booting.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
grep -q X_CMD_DISPATCH "$FIRN_TOOLCHAIN/lib/gpu/vk_mem.fi" || { echo "REPLAY: skipped"; echo "Firn $FIRN_VERSION_USED has no Vulkan compute"; exit 125; }
D=$(mktemp -d)
. tools/lib/summary.sh; summary_begin REPLAY
trap 'summary_guard; [ -z "${REPLAY_KEEP:-}" ] || { mkdir -p "$REPLAY_KEEP" && cp "$D"/serial.txt "$REPLAY_KEEP"/ && { cp "$D"/real/*.png "$REPLAY_KEEP"/ 2>/dev/null || true; }; }; rm -rf "$D"; summary_exit_status || exit 1' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { summary_emit "$pass" "$fail" 0; exit; }

# wallpaper, taskbar, file manager, start menu and the tooltip of the hovered Start button
DUMP_SHOWN=${REPLAY_SHOWN:-5}
MIN_COUNTER_DIFF=20 # the baseline is exact; rounded corners are only a few dozen pixels

boot() { # the desktop with the file manager open and the start menu over it
    cat > "$D/dreh.txt" <<DREH
warteauf 'launcher: ready' || 90
warteauf 'wmd: cycle 2 ' || 90
klickauf start
warteauf 'taskbar: startmenu open' || 30
klickauf start_File Explorer
warteauf 'explorer: start quick=' || 60
marke 'taskbar: startmenu open'
klickauf start
warteneu 'taskbar: startmenu open' || 30
warteauf 'wd-end' || 180
foto s
DREH
    bash tools/design/capture.sh "$D/vm" uitrace=yes accel=kvm drehbuch="$D/dreh.txt" \
        "extra=wigapp=/bin/wmd,blurwin=1,dumpshown=$DUMP_SHOWN wighalt=150" \
        "progs=desktop taskbar settings launcher explorer edit sh echo ls cat theme wmd" > "$D/capture.log" 2>&1
    cp "$D/vm/serial.txt" "$D/serial.txt"
}

build() { # build <source folder> -> $1/replay
    mkdir "$1/src" && tools/gpudesk/stage.sh "$1" "$1/src" > "$1/log" 2>&1 || return 1
    FIRNLIB=$PWD/lib "$FIRNC0" "$1/src/replay.fi" -o "$1/replay" >> "$1/log" 2>&1
}

replay() { # replay <folder with built program> -> prints the differing pixel count
    grep -a '^wd' "$D/serial.txt" > "$1/dump.txt"
    local attempt
    for attempt in 1 2 3; do
        (cd "$1" && timeout 120 ./replay) > "$1/run.log" 2>&1 && break
        cat "$1/run.log" >> "$1/log"
        grep -q 'frame was not drawn' "$1/run.log" && [ "$attempt" != 3 ] || return
    done
    read -r width height < <(awk '$1 == "wd-head" { print $2, $3 }' "$1/dump.txt")
    python3 -I tools/gpudesk/replay_diff.py "$1" "$width" "$height" > "$1/result" || return
    sed 's/.*differ=\([0-9]*\).*/\1/' "$1/result"
}

mutant() { # mutant <name> <sed expression on compose.comp>   the comparison must see it
    mkdir "$D/$1" && cp tools/gpudesk/*.fi tools/gpudesk/compose.comp "$D/$1/"
    sed -i "$2" "$D/$1/compose.comp"
    cmp -s "$D/$1/compose.comp" tools/gpudesk/compose.comp && { bad "counter-proof $1: the mutation changed nothing"; return; }
    glslangValidator -V --target-env vulkan1.0 "$D/$1/compose.comp" -o "$D/$1/compose.spv" > /dev/null \
        && build "$D/$1" || { bad "counter-proof $1: does not build"; return; }
    local n
    n=$(replay "$D/$1")
    [ "${n:-0}" -ge $((BASE + MIN_COUNTER_DIFF)) ] && ok "counter-proof: $1 is noticed ($n pixels)" \
        || bad "counter-proof $1: only ${n:-no} differing pixels"
}

mkdir "$D/real" && cp tools/gpudesk/*.fi tools/gpudesk/compose.spv "$D/real/"
build "$D/real" && ok "the replay builds" || { bad "the replay does not build"; tail -20 "$D/real/log"; finish; }
if [ -n "${REPLAY_DUMP:-}" ]; then cp "$REPLAY_DUMP" "$D/serial.txt"; else boot; fi
grep -aq '^wd-end' "$D/serial.txt" && ok "wmd dumped a scene with $DUMP_SHOWN windows" \
    || { bad "no complete dump"; grep -a '^wmd:' "$D/serial.txt" | tail -5; finish; }
BASE=$(replay "$D/real")
if [ -z "$BASE" ]; then
    grep -q '^SKIP' "$D/real/log" && { summary_note skipped; exit 125; }
    bad "the replay did not run"; tail -5 "$D/real/log"; finish
fi
sed 's/^/        /' "$D/real/result"
[ "$BASE" = 0 ] && ok "the replayed frame is the kernel's screen" || bad "$BASE pixels differ from the kernel's screen"
mutant no-frost 's/mixColour(target\[index\] \& 0xFFFFFFu, source\[here\], cover)/target[index] \& 0xFFFFFFu/'
mutant square-corners 's/return float((inside \* 255u + 32u) \/ 64u) \/ 255.0;/return 1.0;/'
finish
