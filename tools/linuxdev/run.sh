#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxdev/run.sh -- everyday development in the guest with real tools on 4 processors: python multiprocessing
# (musl and glibc), make -j4 with its jobserver, cmake/ninja and long command lines.
#
#   APP_PKGS="python3 make tcc tcc-dev musl-dev cmake ninja" bash tools/linuxapps/prep-apps.sh <workdir>   # once (needs net)
#   /root/jarvis/bin/heavy bash tools/linuxdev/run.sh <workdir> [outdir]
#
# Env: KERNEL (default: built from this tree), SMP (4), ROUNDS (5) repetitions of every make, TMO (900 s),
#      GLIBC_PY (host python for the glibc runs, default /usr/bin/python3; empty switches them off), KEEP=1.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/linuxdev
WD=${1:?workdir with an Alpine root (tools/linuxapps/prep-apps.sh)}
OUT=${2:-$(mktemp -d)}
mkdir -p "$OUT"
[ -n "${KEEP:-}" ] || trap 'rm -f "$OUT"/disk.img' EXIT
SPEC_IN=$WD/run/spec.txt
[ -r "$SPEC_IN" ] || { echo "LINUXDEV: no spec $SPEC_IN, skipped"; exit 0; }

add_dir() { grep -qxF "$1@755" "$OUT/spec.in" || echo "$1@755" >> "$OUT/spec.in"; }
add_file() { echo "$1=$2@${3:-644}" >> "$OUT/spec.in"; }

# The glibc interpreter of the host next to the musl one: binary, loader, libraries and standard library.
add_glibc_python() {
    local py lib version stdlib
    py=$(readlink -f "$1") || return 1
    version=$("$py" -I -c 'import sys;print("%d.%d" % sys.version_info[:2])') || return 1
    stdlib=/usr/lib/python$version
    add_dir /opt/; add_dir /opt/glibc/; add_dir /lib64/; add_dir /lib/x86_64-linux-gnu/
    add_file /opt/glibc/python3 "$py" 755
    add_file /lib64/ld-linux-x86-64.so.2 "$(readlink -f /lib64/ld-linux-x86-64.so.2)" 755
    # every extension module: a library left out would be taken from the musl root, and the glibc loader aborts on it
    for lib in $(ldd "$py" "$stdlib"/lib-dynload/*.so | awk '$2=="=>"{print $3}' | sort -u); do
        add_file "/lib/x86_64-linux-gnu/$(basename "$lib")" "$(readlink -f "$lib")" 755
    done
    while read -r d; do add_dir "$d/"; done < <(find "$stdlib" -type d ! -path '*/__pycache__' ! -path '*/test*' | sort)
    while read -r f; do add_file "$f" "$f"; done \
        < <(find "$stdlib" -type f \( -name '*.py' -o -name '*.so' \) ! -path '*/test*' | sort)
}

cp "$SPEC_IN" "$OUT/spec.in"
add_dir /opt/; add_dir /opt/dev/
add_file /opt/dev/mp_check.py "$HERE/mp_check.py"
GLIBC_PY=${GLIBC_PY-/usr/bin/python3}
[ -z "$GLIBC_PY" ] || add_glibc_python "$GLIBC_PY" || { echo "LINUXDEV: cannot add the glibc python"; exit 1; }
{ echo "ROUNDS=${ROUNDS:-5}"; cat "$HERE/guest.sh"; } > "$OUT/guest.sh"

SPEC="$OUT/spec.in" SMP=${SMP:-4} TMO=${TMO:-900} INODES=${INODES:-30000} DONE=FX-END \
    bash tools/linuxapps/run.sh "$WD" "$OUT/guest.sh" "$OUT/vm" > "$OUT/vm.log" 2>&1 || { tail -5 "$OUT/vm.log"; }
[ -n "${KEEP:-}" ] || rm -f "$OUT/vm/disk.img"

pass=0; fail=0
grep -a -o 'DEV [a-z0-9_]* \(PASS\|FAIL\).*' "$OUT/vm/ser.txt" > "$OUT/results.txt" 2>/dev/null
for name in $(cat "$HERE/required.txt"); do
    line=$(grep -m1 "^DEV $name " "$OUT/results.txt")
    case "$name" in mp_glibc_*) [ -n "$GLIBC_PY" ] || continue ;; esac
    case "$line" in
        "DEV $name PASS"*) pass=$((pass + 1)); echo "  OK    $name" ;;
        *) fail=$((fail + 1)); echo "  FAIL  $name  ${line:-no line (hang or crash)}" ;;
    esac
done
echo "LINUXDEV: $pass passed, $fail failed (serial log: $OUT/vm/ser.txt)"
[ "$fail" = 0 ] && [ "$pass" -gt 0 ]
