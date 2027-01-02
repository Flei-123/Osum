#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `openfile` (host): opening a file never does nothing silently. The handler is built as a program and the
# program it starts is read with strace. Counter-proof: without its last resort the same oracle starts nothing.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/summary.sh
export FIRNLIB="$PWD/lib"
T=$(mktemp -d)
trap 'summary_guard; rm -rf "$T"' EXIT
summary_begin OPENFILE
pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$*"; }
[ ! -e /etc/handlers.conf ] || { echo "OPENFILE: skipped, the host has a handlers.conf"; summary_note skipped; exit 0; }

as --64 -o "$T/hostcrt.o" tools/k11/hostcrt.s || exit 1
build() { # <source tree> <output>
    cp tools/openfile/oracle.fi "$1/oracle.fi"
    "$FIRNC" --profile=app -c "$1/oracle.fi" -o "$2.o" > "$T/build.log" 2>&1 \
        && objcopy --redefine-sym _start=firn_start "$2.o" \
        && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$2" "$T/hostcrt.o" "$2.o" >> "$T/build.log" 2>&1
}
started() { # <oracle> <target>
    "$1" "$2" 2>/dev/null
}
# The handler copy under test asks probe.fi to start programs.
probe() { # <source tree>
    cp tools/openfile/probe.fi "$1/"
    sed -i 's/^import libc.pathname$/import libc.pathname\nimport probe/; s/ulib\.sys(ulib\.SYS_EXEC, /probe.exec(ulib.SYS_EXEC, /g' "$1/handler.fi"
}
check() { # <target> <expected program> <label>
    local got
    got=$(started "$T/open" "$1")
    [ "$got" = "$2" ] && ok "$3" || bad "$3 (started '$got', expected '$2')"
}

cp -r kernel/user "$T/src"
probe "$T/src"
build "$T/src" "$T/open" || { bad "oracle build"; tail -10 "$T/build.log"; summary_emit "$pass" "$fail"; exit 1; }
printf 'MZ\220\0' > "$T/setup.exe"
mkdir "$T/dir"
printf 'data' > "$T/blob.xyz"
printf 'hello' > "$T/note.txt"
check "$T/setup.exe" /bin/openhelp "an .exe without an installed program explains itself"
check "$T/blob.xyz" /bin/openhelp "an unknown file type explains itself"
check "zzz://x" /bin/openhelp "an unknown address explains itself"
check "$T/note.txt" /bin/nedit "a text file opens in the editor"
check "$T/dir" /bin/explorer "a folder opens in Explorer"

cp -r kernel/user "$T/silent"
probe "$T/silent"
sed -i 's/^    return run(help, target)$/    return 0/' "$T/silent/handler.fi"
build "$T/silent" "$T/mute" || { bad "counter-proof build"; tail -10 "$T/build.log"; }
[ -z "$(started "$T/mute" "$T/blob.xyz")" ] && ok "counter-proof: without the last resort nothing happens" \
    || bad "the counter-proof still starts a program"

# One way only: every surface that opens files goes through the handler.
for caller in explorer/expnav.fi deskicons/diact.fi portal/openuri.fi; do
    grep -q 'handler.open_target' "kernel/user/$caller" && ok "$caller uses the handler" || bad "$caller bypasses the handler"
done
summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
