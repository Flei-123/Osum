#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Shared steps of the decoder gates: the player's media core runs natively and is compared with ffmpeg.
# Source from a gate that provides ok(), bad() and TMPD.

hg_requirements() {
    local w
    for w in ffmpeg ffprobe python3 sha256sum; do
        command -v "$w" >/dev/null 2>&1 || { summary_note "skipped, $w is missing"; return 1; }
    done
    python3 -I -c 'import numpy' 2>/dev/null || { summary_note "skipped, numpy is missing"; return 1; }
    ffmpeg -hide_banner -encoders 2>/dev/null | grep libx264 >/dev/null || { summary_note "skipped, ffmpeg has no libx264"; return 1; }
}

hg_build() {
    if bash tools/vplay/build_hostprobe.sh "$TMPD/probe" > "$TMPD/probe.log" 2>&1; then
        ok "the player's media core builds for the host"
    else
        bad "hostprobe does not build"; head -8 "$TMPD/probe.log" | sed 's/^/        /'
        return 1
    fi
}

# hg_probe <file> <out>
hg_probe() { timeout 300 "$TMPD/probe/hostprobe" < "$1" > "$2" 2>&1; }

hg_val() { grep -a -m1 "^$2 " "$1" 2>/dev/null | cut -d' ' -f2; }

# hg_frames <label> <file>: every frame in display order and a seek into the middle equal ffmpeg.
hg_frames() {
    local out="$TMPD/$(basename "$2").probe" report
    hg_probe "$2" "$out"
    if report=$(python3 -I tools/vplay/refhash.py "$2" "$out" 2>&1 </dev/null); then
        ok "$1: $report"
    else
        bad "$1: $report"; grep -av '^frame ' "$out" | head -8 | sed 's/^/        /'
    fi
}

# hg_pcm <label> <file>: lossless sound is byte-identical to ffmpeg's decode.
hg_pcm() {
    local out="$TMPD/$(basename "$2").probe" want map="-ac 2"
    [ -s "$out" ] || hg_probe "$2" "$out"
    # The player puts mono on both speakers at full level; ffmpeg's -ac 2 would attenuate it.
    [ "$(ffprobe -v error -select_streams a:0 -show_entries stream=channels -of csv=p=0 "$2" </dev/null)" = 1 ] \
        && map="-af pan=stereo|c0=c0|c1=c0"
    # shellcheck disable=SC2086
    want=$(ffmpeg -nostdin -v error -i "$2" -map 0:a:0 $map -f s16le - | sha256sum | cut -d' ' -f1)
    if [ "$(hg_val "$out" pcm_sha)" = "$want" ]; then ok "$1: PCM equals ffmpeg"
    else bad "$1: PCM differs (frames $(hg_val "$out" pcm_frames), errors $(hg_val "$out" pcm_errors))"; fi
}

# hg_fuzz <variants> <files...>: damaged files never crash or hang the player.
hg_fuzz() {
    local n=$1; shift
    if python3 -I tools/vplay/fuzz.py "$TMPD/probe/hostprobe" "$TMPD/fuzz" "$n" "$@" > "$TMPD/fuzz.log" 2>&1; then
        ok "damaged input: $(tail -1 "$TMPD/fuzz.log")"
    else
        bad "damaged input: $(tail -1 "$TMPD/fuzz.log")"; grep -a '^CRASH' "$TMPD/fuzz.log" | head -5 | sed 's/^/        /'
    fi
}
