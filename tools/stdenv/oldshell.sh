# SPDX-License-Identifier: GPL-2.0-only
# Sourced by gates for their counter-proof: the shell with the old fixed /bin/ lookup.
# build_old_shell <workdir> <crt.o> <out.elf>; needs $FIRNC.

build_old_shell() {
    local work=$1 crt=$2 out=$3
    rm -rf "$work/old-user"
    cp -r kernel/user "$work/old-user"
    python3 -I - "$work/old-user/cmdsearch.fi" <<'PY' || return 1
import sys
path = sys.argv[1]
text = open(path).read()
anchor, result = "static mut tried:", "        list = stdenv.system_path()\n    }\n    return list\n"
if anchor not in text or result not in text:
    sys.exit("old-lookup mutant no longer applies")
text = text.replace(anchor, 'static mut OLD_BIN: [u8; 5] = "/bin\\0"\n' + anchor, 1)
text = text.replace(result, "        list = stdenv.system_path()\n    }\n    return (&OLD_BIN[0 as usize]) as u64\n", 1)
open(path, "w").write(text)
PY
    "$FIRNC" -c "$work/old-user/sh.fi" -o "$work/old.o" \
        && ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$out" "$crt" "$work/old.o"
}
