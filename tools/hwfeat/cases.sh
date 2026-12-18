#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# QEMU cases of the hwfeat gate. Sourced by run.sh after vm.sh.
# Probe = the registry's test feature (no hardware word): `featbomb=N` makes it fail N seconds after it was armed.

SCRIPT_BODY='sleep 6\necho ==FEAT==\ncat /proc/features\necho ==END==\nreboot'
# Feature words shared by the cases: real features off, probe in the ladder, first boot may arm (empty CMOS in a fresh VM).
BASE="featfirst crashrestart wdt=10"
OFF_REAL="psr:off,vbl:off,xhcirpm:off"

# Journal seeds are built with the independent Python encoder: tools/hwfeat/journal.py.
seed() { python3 -I tools/hwfeat/journal.py make "$2" "$3" "$4" 1 "$D/$1.jrn"; }
PROBE_BANNED=a0000000      # feature 7 (probe): banned + two strikes
PROBE_WHY=10000000         # reason nibble of feature 7: panic

build_kernel() {
    K=${KERNEL:-}
    [ -n "$K" ] && return 0
    K="$D/k.mb"
    bash tools/build-kernel.sh "$K" > "$D/kbuild.log" 2>&1 && ok "kernel builds" || { bad "kernel build"; tail -5 "$D/kbuild.log"; return 1; }
}

vm_cases() {
    build_kernel || return
    build_programs || return
    printf "$SCRIPT_BODY\n" > "$D/s.sh"
    printf 'sleep 3\necho ==FEAT==\ncat /proc/features\necho ==END==\nreboot\n' > "$D/short.sh"
    mkimg std "$D/s.sh"
    mkimg short "$D/short.sh"
    wave_one
    HW=$(header hwid 1 hw)
    [ -n "$HW" ] && ok "hardware id readable in /proc/features ($HW)" || { bad "no hardware id"; return; }
    wave_two
    mutant_kernels
}

# ---- wave 1: ladder cases (each one crashes or reboots by itself) and the hardware id probe
wave_one() {
    runvm panic std 100 "$BASE feat=$OFF_REAL,dc:off,probe:auto featbomb=3 featok=4" &
    runvm hang std 110 "wdt=10 featfirst feat=$OFF_REAL,dc:off,probe:auto featbomb=3 featbombhang featok=4" &
    runvm keep std 120 "$BASE feat=$OFF_REAL,dc:auto,probe:auto featbomb=3 featok=4" &
    runvm control std 40 "$BASE feat=$OFF_REAL,dc:off,probe:auto featok=4" &
    runvm shortrun short 50 "$BASE feat=$OFF_REAL,dc:off,probe:auto featok=300" &
    runvm hwid short 30 "feat=$OFF_REAL,dc:off,probe:off" &
    runvm failrun std 60 "$BASE feat=$OFF_REAL,dc:off,probe:auto featbomb=3 featbombfail featok=60" &
    runvm nowdt std 40 "featfirst crashrestart nowdt feat=$OFF_REAL,dc:off,probe:auto featbomb=3 featok=4" &
    wait
    check_panic
    check_hang
    check_keep
    check_control
    check_clean_shutdown
    check_runtime_fail
    check_no_watchdog
}

arming_lines() { boot_feat "$1" "$2" | grep -c 'arming'; }

check_panic() {
    echo "== a. probe panics 3 s after arming (crashrestart) =="
    [ "$(boot_feat panic 1 | head -1)" = "feat: arming probe" ] && ok "boot 1 arms the probe" || bad "boot 1: $(boot_feat panic 1)"
    boot_feat panic 2 | grep -q '^feat: strike probe' && ok "boot 2 gives the strike to the armed feature" || bad "boot 2: $(boot_feat panic 2)"
    boot_feat panic 2 | grep -q '^feat: arming probe' && ok "boot 2 arms it a second time" || bad "boot 2 does not re-arm"
    boot_feat panic 3 | grep -q '^feat: banned probe' && ok "boot 3 bans it after the second strike" || bad "boot 3: $(boot_feat panic 3)"
    [ "$(arming_lines panic 3)" = 0 ] && ok "boot 3 arms nothing" || bad "boot 3 armed again"
    [ "$(field panic 1 probe status)" = banned ] && [ "$(field panic 1 probe strikes)" = 2 ] && ok "/proc/features: probe banned, 2 strikes" \
        || bad "/proc/features probe: $(field panic 1 probe status) strikes=$(field panic 1 probe strikes)"
    [ "$(field panic 1 probe reason)" = panic ] && ok "reason panic recorded" || bad "reason $(field panic 1 probe reason)"
    diskhas panic "features: armed=probe" && ok "kernel crash report names the armed feature" || bad "crash report without feature line"
    diskhas hang "armed-before: probe" && ok "watchdog hang report names the feature armed before the reset" || bad "hang report without armed-before line"
}

check_hang() {
    echo "== b. probe hangs, the TCO watchdog resets the machine =="
    has hang "last_boot=watchdog" && ok "second boot reports last_boot=watchdog" || bad "no watchdog reset seen"
    boot_feat hang 2 | grep -q '^feat: strike probe' && ok "the hang counts as a strike" || bad "boot 2: $(boot_feat hang 2)"
    boot_feat hang 3 | grep -q '^feat: banned probe' && ok "second hang bans the feature" || bad "boot 3: $(boot_feat hang 3)"
    [ "$(field hang 1 probe reason)" = watchdog ] && ok "reason watchdog recorded" || bad "reason $(field hang 1 probe reason)"
}

check_keep() {
    echo "== c. a confirmed feature stays on while the next one is banned =="
    boot_feat keep 1 | grep -q '^feat: arming dc' && ok "boot 1 arms dc (first candidate)" || bad "boot 1: $(boot_feat keep 1)"
    boot_feat keep 1 | grep -q '^feat: ok dc' && ok "dc reaches its milestone" || bad "no 'ok dc'"
    [ "$(arming_lines keep 1)" = 1 ] && ok "boot 1 armed exactly one feature" || bad "boot 1 armed $(arming_lines keep 1)"
    boot_feat keep 2 | grep -q '^feat: arming probe' && ok "boot 2 arms the next feature, not dc again" || bad "boot 2: $(boot_feat keep 2)"
    [ "$(arming_lines keep 2)" = 1 ] && ok "boot 2 armed exactly one feature" || bad "boot 2 armed $(arming_lines keep 2)"
    boot_feat keep 4 | grep -q '^feat: banned probe' && ok "probe banned after two crashes" || bad "boot 4: $(boot_feat keep 4)"
    [ "$(field keep 2 dc status)" = confirmed ] && [ "$(field keep 2 dc confirmed)" = 1 ] && ok "dc still confirmed and on" \
        || bad "dc: $(field keep 2 dc status)"
}

check_control() {
    echo "== d. counter-proof: the probe does not fail, so no strike =="
    boot_feat control 1 | grep -q '^feat: ok probe' && ok "milestone reached, probe confirmed" || bad "boot 1: $(boot_feat control 1)"
    ! has control "feat: strike" && ok "no strike anywhere" || bad "strike without a failure"
    [ "$(field control 1 probe status)" = confirmed ] && ok "status confirmed in the next boot" || bad "status $(field control 1 probe status)"
}

check_runtime_fail() {
    echo "== e2. run-time health check: strikes without a reboot =="
    [ "$(count failrun 'feat: runtime fail probe')" -ge 2 ] && ok "two run-time failures reported in one boot" || bad "run-time failures: $(count failrun 'feat: runtime fail probe')"
    [ "$(field failrun 1 probe status)" = banned ] && ok "the second one bans the feature at once (same boot)" || bad "status $(field failrun 1 probe status)"
    [ "$(field failrun 1 probe reason)" = runtime ] && ok "reason runtime" || bad "reason $(field failrun 1 probe reason)"
    has failrun "feat: strike" && bad "run-time strikes must not be repeated by the next boot" || ok "next boot does not strike again (clean shutdown after the ban)"
    [ "$(field failrun 2 probe banned)" = 1 ] && ok "the ban survives the reboot" || bad "boot 2 banned=$(field failrun 2 probe banned)"
    diskhas failrun "reason: feature banned" && ok "ban wrote a crash report file" || bad "no ban report on disk"
}

check_no_watchdog() {
    echo "== e3. no watchdog running: nothing is armed, /proc/features says why =="
    ! has nowdt "feat: arming" && ok "nowdt: no feature is armed in any boot" || bad "armed without a watchdog: $(boot_feat nowdt 1)"
    boot_feat nowdt 1 | grep -q '^feat: held back, no watchdog running: probe' && ok "the held candidate is named on the serial line" || bad "boot 1: $(boot_feat nowdt 1)"
    [ "$(header nowdt 1 arming)" = held_no_watchdog ] && ok "/proc/features: arming held_no_watchdog" || bad "arming: $(header nowdt 1 arming)"
    [ "$(field nowdt 1 probe status)" = pending ] && [ "$(field nowdt 1 probe strikes)" = 0 ] && ok "probe stays pending, no strike" || bad "probe: $(field nowdt 1 probe status) strikes=$(field nowdt 1 probe strikes)"
    [ "$(header control 1 arming)" = ready ] && ok "counter-proof: with the watchdog the same words give arming ready" || bad "control arming: $(header control 1 arming)"
}

check_clean_shutdown() {
    echo "== e. clean shutdown before the milestone is no strike =="
    [ "$(feat_blocks shortrun)" -ge 2 ] && ok "$(feat_blocks shortrun) boots" || bad "only $(feat_blocks shortrun) boots"
    ! has shortrun "feat: strike" && ok "no strike after orderly reboots" || bad "strike after a clean reboot"
    [ "$(arming_lines shortrun 2)" = 1 ] && ok "the unconfirmed feature is armed again" || bad "boot 2 armed $(arming_lines shortrun 2)"
}

# ---- wave 2: the journal file
wave_two() {
    seed ban "${HW#0x}" "$PROBE_BANNED" "$PROBE_WHY"
    seed other 1234 "$PROBE_BANNED" "$PROBE_WHY"
    head -c 60 "$D/ban.jrn" > "$D/half.jrn"
    head -c 93 /dev/urandom > "$D/junk.jrn"
    local W="feat=$OFF_REAL,dc:off,probe:auto featok=300"
    mkimg jban "$D/short.sh" "/var/jarvis/feat.jrn=$D/ban.jrn"
    mkimg jother "$D/short.sh" "/var/jarvis/feat.jrn=$D/other.jrn"
    mkimg jhalf "$D/short.sh" "/var/jarvis/feat.jrn=$D/half.jrn"
    mkimg jjunk "$D/short.sh" "/var/jarvis/feat.jrn=$D/junk.jrn"
    mkimg jbak "$D/short.sh" "/var/jarvis/feat.jrn=$D/junk.jrn" "/var/jarvis/feat.bak=$D/ban.jrn"
    printf 'probe\n' > "$D/request.txt"
    mkimg jretry "$D/short.sh" "/var/jarvis/feat.jrn=$D/ban.jrn" "/tmp/feat.retry=$D/request.txt"
    runvm jban jban 60 "$W" &
    runvm jother jother 60 "$W" &
    runvm jhalf jhalf 60 "$W" &
    runvm jjunk jjunk 60 "$W" &
    runvm jbak jbak 60 "$W" &
    runvm jretry jretry 70 "$W" &
    runvm jnone short 60 "$W" &
    wait
    check_journal
}

check_journal() {
    echo "== f. journal file: restored, damaged, foreign, fallback =="
    [ "$(header jban 1 journal)" = ok ] && ok "valid journal is read" || bad "journal: $(header jban 1 journal)"
    [ "$(field jban 1 probe status)" = banned ] && ok "ban from the journal applies although the CMOS store was empty" || bad "probe: $(field jban 1 probe status)"
    ! has jban "feat: arming" && ok "nothing is armed in any boot" || bad "armed despite the ban"
    [ "$(header jban 1 store)" = lost ] && ok "empty CMOS store next to a valid journal is reported as store=lost" || bad "store: $(header jban 1 store)"
    [ "$(header jnone 1 store)" = fresh ] && ok "empty CMOS store without a journal is a fresh machine (store=fresh)" || bad "jnone store: $(header jnone 1 store)"
    [ "$(header jban 2 store)" = valid ] && ok "...and the store is valid again at the next boot (this CMOS keeps its bytes)" || bad "jban boot 2 store: $(header jban 2 store)"
    [ "$(field jban 1 probe reason)" = panic ] && ok "reason comes from the journal" || bad "reason $(field jban 1 probe reason)"
    [ "$(header jother 1 journal)" = other_hw ] && ok "journal of other hardware is recognised" || bad "journal: $(header jother 1 journal)"
    [ "$(field jother 1 probe status)" != banned ] && ok "...and its bans are not taken over" || bad "foreign ban applied"
    [ "$(header jhalf 1 journal)" = damaged ] && ok "half-written journal is damaged, not trusted" || bad "journal: $(header jhalf 1 journal)"
    [ "$(header jjunk 1 journal)" = damaged ] && ok "random bytes are damaged" || bad "journal: $(header jjunk 1 journal)"
    [ "$(field jjunk 1 probe banned)" = 0 ] && ok "damaged journal bans nothing" || bad "junk journal banned"
    [ "$(header jjunk 2 journal)" = ok ] && ok "the damaged file is replaced by a valid one in the same boot" || bad "boot 2 journal: $(header jjunk 2 journal)"
    [ "$(header jbak 1 journal)" = ok ] && [ "$(field jbak 1 probe status)" = banned ] && ok "feat.bak takes over when feat.jrn is damaged" \
        || bad "bak: $(header jbak 1 journal) $(field jbak 1 probe status)"
    [ "$(header jnone 1 journal)" = missing ] || [ "$(header jnone 1 journal)" = ok ] && ok "no journal: boots normally" || bad "journal: $(header jnone 1 journal)"
    [ "$(header jnone 2 journal)" = ok ] && ok "first flush creates the journal" || bad "boot 2 journal: $(header jnone 2 journal)"
    echo "== g. \"try again\" request =="
    boot_feat jretry 1 | grep -q '^feat: retry probe' && ok "request file is taken" || bad "no retry: $(boot_feat jretry 1)"
    [ "$(field jretry 1 probe banned)" = 0 ] && [ "$(field jretry 1 probe strikes)" = 0 ] && ok "ban and strikes cleared" || bad "probe after retry: banned=$(field jretry 1 probe banned)"
    boot_feat jretry 2 | grep -q '^feat: arming probe' && ok "the feature enters the ladder again" || bad "boot 2: $(boot_feat jretry 2)"
}

# ---- mutants of the kernel side: the same cases must go red
mutant_kernels() {
    echo "== h. counter-proofs: mutated library, same QEMU case =="
    stage_lib "$D/mutlib"
    sed -i 's/^const STRIKE_LIMIT: u64 = 2/const STRIKE_LIMIT: u64 = 9/' "$D/mutlib/hwfeat/featstate.fi"
    sed -i 's/^        out = add_strike(out, blamed - 1)/        out = out/' "$D/mutlib/hwfeat/featstate.fi"
    KERNEL_FIRNLIB="$D/mutlib" bash tools/build-kernel.sh "$D/mut.mb" > "$D/mutbuild.log" 2>&1 || { bad "mutant kernel build"; tail -3 "$D/mutbuild.log"; return; }
    local K_SAVE=$K
    K="$D/mut.mb"
    runvm mpanic std 70 "$BASE feat=$OFF_REAL,dc:off,probe:auto featbomb=3 featok=4"
    K=$K_SAVE
    [ "$(boots_of mpanic)" -ge 3 ] && ok "mutant kernel reached boot $(boots_of mpanic)" || bad "mutant kernel booted $(boots_of mpanic) times"
    [ "$(count mpanic 'feat: arming probe')" -ge 4 ] && ok "mutant keeps arming the failing feature ($(count mpanic 'feat: arming probe') times, the real kernel stops after 2)" \
        || bad "mutant armed it only $(count mpanic 'feat: arming probe') times"
    has mpanic "feat: banned" && bad "mutant bans" || ok "mutant never bans (the ladder needs the strike code)"
}
