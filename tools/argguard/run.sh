#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/argguard/run.sh -- shell mistakes that only show when a gate has something to report.
#
#   bash tools/argguard/run.sh
#
# In `X=$(cmd "${1:?usage}")` the failed check only ends the subshell: the script goes on with an empty X, and a later
# `rm -rf "$X/root"` deletes /root. The check has to stand on its own line: : "${1:?usage}"
#
# Second rule (unbound.py): a `set -u` script must not read a variable it never assigns; a half-done rename in a
# failure branch ends the gate with "unbound variable" instead of the finding.
#
# Third rule: socat to a QEMU monitor needs -t. Without it socat hangs up 0.5 s after sending; a QEMU that stalls longer
# on a busy host then drops the key, click or screenshot unread, and the gate blames the guest for lost input.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin ARGGUARD

PATTERN='\$\([^)]*\$\{[0-9A-Za-z_]+:\?'
pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT

scan() {
    grep -rnE --include='*.sh' --exclude-dir=.git --exclude-dir=argguard "$PATTERN" "$1"
}

if scan . > "$work/real.log"; then
    bad "required-argument checks inside \$( ): the script runs on with an empty value"
    head -20 "$work/real.log"
else
    ok "no required-argument check inside \$( )"
fi

printf 'WD=$(realpath -m "${1:?workdir}")\n' > "$work/planted.sh"
if scan "$work" > /dev/null; then
    ok "counter-proof: a planted check inside \$( ) is caught"
else
    bad "counter-proof: a planted check inside \$( ) was not caught"
fi

hasty_monitor() {
    grep -rnIiE --exclude-dir=argguard 'socat +(- +)?["'"'"']?unix-connect' "$1"
}
if hasty_monitor tools > "$work/monitor.log"; then
    bad "socat to a QEMU monitor without -t10: commands get lost on a busy host"
    head -20 "$work/monitor.log"
else
    ok "every monitor command waits for QEMU to read it"
fi
printf 'echo quit | socat - "UNIX-CONNECT:$SOCK"\n' > "$work/hasty.sh"
if hasty_monitor "$work/hasty.sh" > /dev/null; then
    ok "counter-proof: a monitor command that does not wait is caught"
else
    bad "counter-proof: a monitor command that does not wait was not caught"
fi

# Two needs of many gates have one shared way each (tools/lib); a private copy fails only in a full run.
# bootreg/stick.sh is exempt: it works on the files of a real stick, which no build can stand in for.
private_copy() {
    grep -rnE --include='*.sh' --exclude-dir=argguard --exclude-dir=lib --exclude=stick.sh \
        'STICK_IMG:\?|^[^#]*git archive [^|]*\| *tar ' "$1"
}
if private_copy tools > "$work/private.log"; then
    bad "use need_stick_img (lib/stick-img.sh) and old_tree (lib/oldtree.sh)"
    head -20 "$work/private.log"
else
    ok "stick images and old trees come from tools/lib"
fi
printf 'git archive HEAD | tar -x -C "$D"\n' > "$work/copy.sh"
if private_copy "$work/copy.sh" > /dev/null; then
    ok "counter-proof: a private old-tree unpack is caught"
else
    bad "counter-proof: a private old-tree unpack was not caught"
fi

# The shell behaviour the rule rests on, without touching any file.
if [ "$(bash -c 'x=$(echo "${1:?}"); echo went-on' 2>/dev/null)" = went-on ]; then
    ok "inside \$( ) the check does not stop the script"
else
    bad "this shell stops on a check inside \$( ): the rule may be obsolete"
fi
if [ -z "$(bash -c ': "${1:?}"; echo went-on' 2>/dev/null)" ]; then
    ok "a check on its own line stops the script"
else
    bad "a check on its own line does not stop the script"
fi

if python3 -I tools/argguard/unbound.py tools > "$work/unbound.log"; then
    ok "no set -u script reads a variable it never assigns"
else
    bad "set -u scripts read variables they never assign"
    head -20 "$work/unbound.log"
fi

mkdir "$work/unbound"
printf 'set -u\nsurvived=1\necho "started=$started"\n' > "$work/unbound/planted.sh"
if python3 -I tools/argguard/unbound.py "$work/unbound" > /dev/null; then
    bad "counter-proof: a planted unbound variable was not caught"
else
    ok "counter-proof: a planted unbound variable is caught"
fi

summary_emit "$pass" "$fail" 6
