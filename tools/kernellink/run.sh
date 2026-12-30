#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Ratchet: the kernel image is linked only through tools/lib/kernellink.sh.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
. tools/lib/summary.sh

TMPD=$(mktemp -d)
summary_begin KERNELLINK
trap 'summary_guard; rm -rf "$TMPD"' EXIT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# A full kernel link cannot do without the entry symbol of kernel.ld, so its definition marks a copy.
private_links() {
    grep -rlE --include='*.sh' --include='*.py' -e '--defsym[= ]"?KERNEL_MAIN=' "$1" \
        | grep -vE '/(lib/kernellink\.sh|kernellink/run\.sh)$'
}

found=$(private_links tools)
[ -z "$found" ] && ok "no gate or build script links the kernel on its own" \
    || { bad "private kernel link command in:"; printf '        %s\n' $found; }

users=$(grep -rlE --include='*.sh' '(^|[ &;])kernel_link ' tools | grep -v '^tools/kernellink/')
unsourced=""
for f in $users; do
    [ "$f" = tools/lib/kernellink.sh ] || grep -q 'lib/kernellink\.sh' "$f" || unsourced="$unsourced $f"
done
[ -z "$unsourced" ] && ok "every caller sources the shared link" || bad "kernel_link used without sourcing it:$unsourced"

mkdir -p "$TMPD/copy"
printf 'ld -n -T kernel/kernel.ld --defsym=KERNEL_MAIN=_F0.kernel_main -o k.elf\n' > "$TMPD/copy/run.sh"
[ -n "$(private_links "$TMPD")" ] && ok "negative control: a copied link command is found" \
    || bad "negative control: a copied link command goes unnoticed"

summary_emit "$pass" "$fail" 3
summary_exit_status
