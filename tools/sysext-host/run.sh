#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/sysext-host/run.sh -- host test of lib/sysext/{points,registry,text}.fi plus MUTATIONS: each mutated copy of the
# libs must turn tools/sysext-host/host.fi red (the counter-probes of the system-extension rights). No QEMU, seconds.
#   bash tools/sysext-host/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

build_run() { # libdir out -> exit code of the test, output in $2.txt
    FIRNLIB="$1" "$FIRNC" --profile=app tools/sysext-host/host.fi -o "$2" > "$2.build" 2>&1 || return 99
    "$2" > "$2.txt"
}

build_run "$PWD/lib" "$T/real"; rc=$?
if [ "$rc" = 0 ]; then ok "host test green ($(tail -1 "$T/real.txt"))"; else bad "host test rc=$rc"; grep -v '^warning' "$T/real.build" | head; grep '^FAIL' "$T/real.txt" | head; fi

# the libs build in profile kernel (no std.rt, no heap): the broker and the kernel import them
cat > "$T/kcheck.fi" <<'EOK'
profile kernel
import sysext.points
import sysext.registry
import sysext.text
import sysext.handlers
export { u_start }
fn u_start(args: u64) -> u64 {
    return registry.register(args, points.X_TRAY, args, args, 0, 0) + text.serialize(args, 0) + handlers.rewrite(args, 0, args, 0)
}
EOK
if FIRNLIB="$PWD/lib" "$FIRNC" --profile=kernel -c "$T/kcheck.fi" -o "$T/kcheck.o" > "$T/kcheck.build" 2>&1; then
    ok "sysext libs compile in profile kernel"
else
    bad "sysext libs do not compile in profile kernel"; grep -v '^warning' "$T/kcheck.build" | head
fi

# the settings-area table of the doc is generated from the schema: it must not drift
if python3 -I tools/sysext-host/areas.py etc/settings.schema docs/SYSTEM-EXTENSIONS.md > "$T/areas.txt" 2>&1; then
    ok "settings area table in docs/SYSTEM-EXTENSIONS.md matches etc/settings.schema"
else
    bad "settings area table: $(head -1 "$T/areas.txt")"
fi

# mutate NAME FILE OLD NEW -- the first occurrence of OLD in lib/sysext/FILE becomes NEW
mutate() {
    local d="$T/m-$1"; mkdir -p "$d"; cp -r lib "$d/lib"
    python3 - "$d/lib/sysext/$2" "$3" "$4" <<'EOP' || { bad "mutation '$1': pattern not found"; return; }
import sys
p, old, new = sys.argv[1:4]
s = open(p).read()
if old not in s:
    sys.exit(1)
open(p, "w").write(s.replace(old, new, 1))
EOP
    build_run "$d/lib" "$d/t"; local r=$?
    if [ "$r" = 1 ]; then ok "mutation '$1' is caught ($(grep -c '^FAIL' "$d/t.txt") red)"
    elif [ "$r" = 99 ]; then bad "mutation '$1' does not even compile"
    else bad "mutation '$1' SURVIVED (test stays green)"; fi
}
mutate no-ceiling-check registry.fi "    if ceiling == policy.CEIL_NONE || (ceiling & right) == 0 {
        return R_UNDECLARED
    }" ""
mutate no-grant-check registry.fi "    if (mask & right) == 0 {
        return R_ASK
    }" ""
mutate defaults-silent points.fi "return point == X_DEFAULTS" "return false"
mutate app-confirms registry.fi "    if policy.label_app(caller) != 0 {
        return R_FORBIDDEN
    }
    if entry_state(i) != S_PENDING {" "    if entry_state(i) != S_PENDING {"
mutate app-removes-foreign registry.fi "    if who != 0 && !same(who, entry_app(i)) {
        return R_FORBIDDEN
    }" ""
mutate no-per-app-limit registry.fi "    if owned_count(a, point) >= points.max_per_app(point) {
        return R_LIMIT
    }" ""
mutate uninstall-leftover registry.fi "        if st[i as usize] != 0 && same(entry_app(i), a) {
            st[i as usize] = 0 as u8
            n = n + 1" "        if st[i as usize] == (S_ACTIVE as u8) && same(entry_app(i), a) {
            st[i as usize] = 0 as u8
            n = n + 1"
mutate revoke-keeps-entries registry.fi "(mask & points.right_of(entry_point(i))) == 0 {" "(mask & points.right_of(entry_point(i))) == 1 << 40 {"
mutate other-app-removed registry.fi "if st[i as usize] != 0 && same(entry_app(i), a) && (mask &" "if st[i as usize] != 0 && (mask &"
mutate pending-visible registry.fi "if st[i as usize] == (S_ACTIVE as u8) && (pt[i as usize] as u64) == point {" "if st[i as usize] != 0 && (pt[i as usize] as u64) == point {"
mutate point-gets-wrong-right points.fi "    if point == X_TRAY {
        return policy.P_TRAY
    }" "    if point == X_TRAY {
        return policy.P_NOTIFY
    }"
mutate audit-injection text.fi "n = put_safe(out, cap, n, k)" "n = put(out, cap, n, k)"
mutate pending-lost-in-file text.fi "let pending: bool = octets.ld8((&tok_state[0]) as u64, 0) == 112" "let pending: bool = false"
mutate default-untagged handlers.fi "if !line_tagged(old, at, e) {" "if true {"
mutate default-pending-written handlers.fi "registry.entry_state(i) == registry.S_ACTIVE &&" ""
mutate default-scheme-written handlers.fi "&& is_file_type(i) {" "{"
mutate default-case-kept handlers.fi "n = put_lower(out, cap, n, registry.entry_key(i))" "n = put(out, cap, n, registry.entry_key(i))"

printf '\nSYSEXT-HOST-GATE: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
