#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# The services contract (tools/svcconf) for a signed-in ordinary account: file dialogs, dialogs, clipboard, storage.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
OUT=$(mktemp -d)
trap '[ -n "${SVCSESSION_KEEP:-}" ] && cp -r "$OUT" "$SVCSESSION_KEEP"; rm -rf "$OUT"' EXIT
export DESIGNBUILD="$OUT/build"
PROGS="glogin desktop taskbar launcher explorer dialogd svcconf sh echo ls cat"
mkdir -p "$OUT/run"
# svcconf stands in for the file manager: the launcher starts registered programs only
AUDIT_HOME_OWNER=1 DESIGNREBUILD=1 AUDIT_MKFS_EXTRA="/bin/explorer=$DESIGNBUILD/svcconf.elf" \
    bash tools/design/audit.sh "$OUT/run" accel=kvm uitrace=yes lang=en halt=900 progs="$PROGS" autologin=tester \
    extra="anmeldung wmshell" drehbuch="$PWD/tools/svcsession/script.txt" > "$OUT/run.log" 2>&1
python3 -I tools/svcconf/check.py "$OUT/run/serial.txt" > "$OUT/checks" 2>&1
pass=$(grep -c '^CHECK [^ ]* ok' "$OUT/checks"); fail=$(grep -c '^CHECK [^ ]* fail' "$OUT/checks")
cat "$OUT/checks"
[ "$pass" -ge 30 ] || { grep -a 'svcconf\|dialogd' "$OUT/run/serial.txt" | tail -30; tail -15 "$OUT/run.log"; }
echo "SVCSESSION: $pass passed, $fail failed"
[ "$fail" = 0 ] && [ "$pass" -ge 30 ]
