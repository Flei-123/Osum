#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/progcache/run.sh -- the "$FIRNC" of tools/lib/firnenv.sh gives every script the SAME object and the SAME messages as the
# compiler itself, only without compiling twice (tools/kernel/firnc-cached.sh, tools/kernel/buildcache.sh bc_cc).
# A tiny tree of its own, host only, a few seconds.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/summary.sh
summary_begin PROGCACHE
T=$(mktemp -d); trap 'rm -rf "$T"; summary_guard' EXIT
pass=0; fail=0
ok()    { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad()   { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
check() { local label=$1; shift; if "$@"; then ok "$label"; else bad "$label"; fi; }

COMPILER=$FIRNC_REAL
TREE=$T/tree
export OSUM_BUILD_CACHE="$T/cache" FIRNLIB="$TREE/lib"

mkdir -p "$TREE/kernel/user" "$TREE/lib/part"
cat > "$TREE/kernel/user/mini.fi" <<'FIRN'
profile app
import part.value

const NOTE: str = __include_str("mini.txt")

#[export_c]
fn mini_value() -> u64 {
    let note: str = NOTE
    let raw: *u8 = 4096 as *u8
    return value.get() + (note.n as u64) + (raw as u64)
}

fn main() {
    let _value: u64 = mini_value()
}
FIRN
printf 'fn get() -> u64 {\n    return 7\n}\n' > "$TREE/lib/part/value.fi"
printf 'hello\n' > "$TREE/kernel/user/mini.txt"

# Counts how often the compiler really runs; the hook runs after the compile has read its sources.
cat > "$T/counting-firnc" <<COUNT
#!/bin/sh
echo run >> "$T/runs"
"$COMPILER" "\$@"
rc=\$?
[ -x "$T/hook" ] && "$T/hook"
exit \$rc
COUNT
chmod +x "$T/counting-firnc"
export FIRNC_REAL="$T/counting-firnc"

compile()  { (cd "$TREE" && "$FIRNC" -c --profile=app --unsafe=warn kernel/user/mini.fi -o "$T/$1.o" > "$T/$1.log" 2>&1); }
plain()    { (cd "$TREE" && "$COMPILER" -c --profile=app --unsafe=warn kernel/user/mini.fi -o "$T/$1.o" > "$T/$1.log" 2>&1); }
runs()     { grep -c run "$T/runs" 2>/dev/null; }
runs_are() { [ "$(runs)" = "$1" ]; }
same()     { cmp -s "$T/$1" "$T/$2"; }
differs()  { ! same "$1" "$2"; }

echo "== same result, one compile =="
plain direct || { bad "the fixture does not compile: $(head -3 "$T/direct.log")"; summary_emit "$pass" "$fail"; exit 1; }
check "the fixture makes the compiler print something" test -s "$T/direct.log"
compile first; compile second
check "two calls, one compile" runs_are 1
check "first call: object of the compiler" same first.o direct.o
check "second call: object of the compiler" same second.o direct.o
check "second call prints the compiler's messages again" same second.log direct.log
cp -a "$TREE" "$T/other"
(cd "$T/other" && FIRNLIB="$T/other/lib" "$FIRNC" -c --profile=app --unsafe=warn kernel/user/mini.fi -o "$T/moved.o" 2>/dev/null)
check "another worker dir with the same sources shares the object" runs_are 1

echo "== every source counts =="
sed -i 's/return 7/return 8/' "$TREE/lib/part/value.fi"
compile import; check "a changed import compiles again" runs_are 2
check "... into another object" differs import.o first.o
printf 'hello world\n' > "$TREE/kernel/user/mini.txt"
compile text; check "a changed __include_str file compiles again" runs_are 3
sed -i 's/return 8/return 7/' "$TREE/lib/part/value.fi"; printf 'hello\n' > "$TREE/kernel/user/mini.txt"
compile back; check "the old text again is a hit" runs_are 3
check "... with the old object" same back.o first.o
(cd "$TREE" && "$FIRNC" -c --profile=app --opt-level=dev kernel/user/mini.fi -o "$T/dev.o" 2>/dev/null)
check "other flags compile again" runs_are 4

echo "== an edit during the compile is never stored =="
printf 'hello again\n' > "$TREE/kernel/user/mini.txt"
printf '#!/bin/sh\nsed -i "s/return 7/return 9/" "%s/lib/part/value.fi"\n' "$TREE" > "$T/hook"; chmod +x "$T/hook"
compile raced; rm -f "$T/hook"
plain nine; compile after
check "the next call compiles the new text" runs_are 6
check "... and gets its object" same after.o nine.o

echo "== parallel gates of one tree =="
printf 'hello parallel\n' > "$TREE/kernel/user/mini.txt"
printf '#!/bin/sh\nsleep 1\n' > "$T/hook"; chmod +x "$T/hook"
for n in 1 2 3 4; do compile "par$n" & done; wait
rm -f "$T/hook"
check "four calls at once, one compile" runs_are 7
check "all four get the object" test "$(cat "$T"/par?.o | wc -c)" = "$((4 * $(stat -c%s "$T/par1.o")))"

echo "== everything else goes straight to the compiler =="
printf 'fn broken( {\n' > "$TREE/kernel/user/broken.fi"
(cd "$TREE" && "$FIRNC" -c kernel/user/broken.fi -o "$T/broken.o" > "$T/broken.log" 2>&1); rc=$?
(cd "$TREE" && "$COMPILER" -c kernel/user/broken.fi -o "$T/broken.o" > "$T/broken-direct.log" 2>&1); direct_rc=$?
check "a compile error keeps its exit code" test "$rc" = "$direct_rc" -a "$rc" != 0
check "... and its text" same broken.log broken-direct.log
stored=$(ls "$T/cache/p" | wc -l)
(cd "$TREE" && "$FIRNC" -c --profile=app "$T/other/kernel/user/mini.fi" -o "$T/copy.o" 2>/dev/null)
(cd "$TREE" && FIRNLIB="$T/other/lib" "$FIRNC" -c --profile=app --unsafe=warn kernel/user/mini.fi -o "$T/lib.o" 2>/dev/null)
(cd "$TREE" && OSUM_BUILD_CACHE=off "$FIRNC" -c --profile=app --unsafe=warn kernel/user/mini.fi -o "$T/off.o" 2>/dev/null)
check "copies outside the tree, a foreign FIRNLIB and OSUM_BUILD_CACHE=off store nothing" test "$(ls "$T/cache/p" | wc -l)" = "$stored"
check "--version is the compiler's" test "$("$FIRNC" --version)" = "$("$COMPILER" --version)"

summary_emit "$pass" "$fail" 20
