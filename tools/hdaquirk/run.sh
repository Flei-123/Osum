#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/hdaquirk/run.sh -- HD-audio quirk table (lib/hdaquirk): plan oracle on the host, negative controls
# (mutated table must turn the oracle red) and the driver wiring. The QEMU side is in tools/audioproc.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

if "$FIRNC" tools/hdaquirk/oracle.fi -o "$T/oracle" 2> "$T/o.err"; then
    "$T/oracle" > "$T/out.txt" 2>&1
    nok=$(grep -c '^OK' "$T/out.txt")
    nbad=$(grep -c '^FAIL' "$T/out.txt")
    sed -n 's/^FAIL /  FAIL  oracle: /p' "$T/out.txt"
    [ "$nbad" = 0 ] && [ "$nok" -ge 45 ] && ok "oracle: $nok promises OK, no FAIL" || bad "oracle: ok=$nok fail=$nbad"
else
    bad "oracle does not build"; head -10 "$T/o.err"
fi

mutate() {
    local name=$1 expr=$2 file=${3:-lib/hdaquirk/quirktab.fi}
    local L="$T/lib-$name"
    mkdir -p "$L/hdaquirk"
    for d in lib/*; do
        [ "$(basename "$d")" = hdaquirk ] || ln -s "$ROOT/$d" "$L/$(basename "$d")"
    done
    cp lib/hdaquirk/*.fi "$L/hdaquirk/"
    sed -e "$expr" "$file" > "$L/hdaquirk/$(basename "$file")"
    if cmp -s "$file" "$L/hdaquirk/$(basename "$file")"; then
        bad "control $name: the mutation did not change the file"
        return
    fi
    if ! FIRNLIB="$L" "$FIRNC" tools/hdaquirk/oracle.fi -o "$T/o-$name" 2> /dev/null; then
        bad "control $name: mutated oracle does not build"
        return
    fi
    local nf
    nf=$("$T/o-$name" 2>&1 | grep -c '^FAIL')
    [ "$nf" -gt 0 ] && ok "control $name: oracle goes red ($nf FAIL)" || bad "control $name: oracle stays green on a broken table"
}
mutate wrongid     's/^const ID_ALC274: u64 = 0x10ec0274/const ID_ALC274: u64 = 0x10ec0275/'
mutate nouaj       's/^const UAJ_VREF_BY_VERB: u64 = 0x0018/const UAJ_VREF_BY_VERB: u64 = 0x0000/'
mutate wrongcoef   's/^const COEF_UAJ_VREF: u64 = 0x6b/const COEF_UAJ_VREF: u64 = 0x6a/'
mutate anydevice   's/if (id \& 0xFFFF) != ANY \&\& (id \& 0xFFFF) != (codec_id \& 0xFFFF) {/if false {/'
mutate keepdepop   's/if hp_pin == 0 {/if false {/'
mutate nosubsys    's/return want == ANY || want == have/return true/'
mutate norowmask   's/plan_mask = plan_mask | (1 << r)/plan_mask = plan_mask/'
mutate wrongsurface 's/^const SUBSYS_SURFACE_L4: u64 = 0x10ec123e/const SUBSYS_SURFACE_L4: u64 = 0x10ec123f/'
mutate nojdreset   's/^const HP_JD_RESET: u64 = 0x8000/const HP_JD_RESET: u64 = 0x0000/'
mutate wrongjdcoef 's/^const COEF_HP_JD: u64 = 0x4a/const COEF_HP_JD: u64 = 0x4b/'
mutate hpbeforespk 's/^const OUT_SPEAKER: u64 = 380/const OUT_SPEAKER: u64 = 350/' lib/hdaquirk/pinpick.fi
mutate noplugbonus 's/^const PLUG_BONUS: u64 = 3/const PLUG_BONUS: u64 = 0/' lib/hdaquirk/pinpick.fi
mutate emptyjackok 's/^const EMPTY_JACK_MALUS: u64 = 1/const EMPTY_JACK_MALUS: u64 = 0/' lib/hdaquirk/pinpick.fi
mutate micpresdet  's/^const PINCAP_PRES_DETECT: u64 = 0x04/const PINCAP_PRES_DETECT: u64 = 0x00/' lib/hdaquirk/pinpick.fi
mutate lineinbonus 's/if dev != DEV_MIC_IN || conn_of/if conn_of/' lib/hdaquirk/pinpick.fi
mutate sensebit    's/^const SENSE_PRESENT: u64 = 0x80000000/const SENSE_PRESENT: u64 = 0x40000000/' lib/hdaquirk/automute.fi
mutate keepspeaker '/^fn speaker_ctl/,/^}/s/^        return 0$/        return base_ctl/' lib/hdaquirk/automute.fi
mutate keepeapd    '/^fn speaker_eapd/,/^}/s/^        return 0$/        return EAPD_ON/' lib/hdaquirk/automute.fi
mutate nopresdet   's/^const PINCAP_PRES_DETECT: u64 = 0x04/const PINCAP_PRES_DETECT: u64 = 0x00/' lib/hdaquirk/automute.fi
mutate samepin     's/hp_pin != out_pin \&\& //' lib/hdaquirk/automute.fi

grep -q 'quirktab.plan_build' kernel/drv/snd/hda/hda.fi kernel/drv/snd/hda/hdacore/*.fi \
    && ok "the driver builds its quirk plan from the table" || bad "hda.fi no longer calls quirktab.plan_build"
grep -q 'apply_quirks(state)' kernel/drv/snd/hda/hda.fi kernel/drv/snd/hda/hdacore/*.fi \
    && ok "the driver applies quirks before the output path" || bad "hda.fi does not call apply_quirks"
grep -q 'hda_jack.arm(state, hp, routed)' kernel/drv/snd/hda/hdacore/hda_path.fi \
    && ok "the output path setup arms the headphone auto-mute" || bad "hda_path.fi does not arm the jack"
grep -q 'hda_ctrl.cmd(state, cad, spk, hda_base.V_SET_EAPD, automute.speaker_eapd(plugged))' kernel/drv/snd/hda/hdacore/hda_jack.fi \
    && ok "the auto-mute switches the speaker EAPD with the plug" || bad "hda_jack.fi does not switch the speaker EAPD"
grep -q 'pinpick.mic_score' kernel/drv/snd/hda/hdacore/hda_capture.fi \
    && ok "the capture path ranks pins with the shared mic policy" || bad "hda_capture.fi does not use pinpick.mic_score"
grep -q 'pinpick.out_score' kernel/drv/snd/hda/hdacore/hda_ctrl.fi \
    && ok "the output path ranks pins with the shared output policy" || bad "hda_ctrl.fi does not use pinpick.out_score"
grep -q 'o.pump = hda_jack.poll' kernel/drv/snd/hda/hdacore/hda_capture.fi \
    && ok "the audio tick polls the headphone jack" || bad "hda ops do not poll the jack"

echo "hdaquirk: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
