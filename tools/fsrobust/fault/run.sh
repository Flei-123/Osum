#!/usr/bin/env bash
# Journal fault sweep: the real kernel/fs/ofsj*.fi against a fake disk whose
# writes and flushes fail on demand (no QEMU, a few seconds).
#   bash tools/fsrobust/fault/run.sh
set -uo pipefail
cd "$(dirname "$0")/../../.."

. tools/lib/firnenv.sh
export FIRNLIB="$PWD/lib"

D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT

# A tree that looks like kernel/ to the journal: real sources, faked neighbours.
assemble() {
    local tree=$1
    mkdir -p "$tree/fs" "$tree/lib/kstate"
    cp -r tools/fsrobust/fault/fake/. "$tree/"
    cp tools/fsrobust/fault/oracle.fi "$tree/"
    cp kernel/fs/ofsj.fi "$tree/fs/"
    [ -d kernel/fs/ofsj ] && cp -r kernel/fs/ofsj "$tree/fs/"
    cp kernel/lib/kstate/ksfs.fi kernel/lib/kstate/ksproc.fi "$tree/lib/kstate/"
    sed -i 's/^profile kernel$/profile app/' "$tree"/fs/ofsj.fi "$tree"/lib/kstate/*.fi
    [ -d "$tree/fs/ofsj" ] && sed -i 's/^profile kernel$/profile app/' "$tree"/fs/ofsj/*.fi
    return 0
}

sweep() {
    local tree=$1
    "$FIRNC" --profile=app "$tree/oracle.fi" -o "$tree/oracle" > "$tree/build.txt" 2>&1 \
        || { sed 's/^/        /' "$tree/build.txt" | head -30; return 2; }
    "$tree/oracle"
}

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

assemble "$D/real"
if sweep "$D/real" > "$D/real.txt"; then
    ok "no transaction lost or half applied: $(tr '\n' ' ' < "$D/real.txt")"
else
    bad "the journal breaks its promise under write/flush faults"
    sed 's/^/        /' "$D/real.txt"
fi

# Counter-proof: putting any of the old shortcuts back must turn the sweep red.
mutant() {
    local name=$1 file=$2 from=$3 to=$4
    local tree="$D/m$((pass+fail))"
    assemble "$tree"
    python3 -I -c 'import sys
p, a, b = sys.argv[1:4]
s = open(p, encoding="latin-1").read()
sys.exit(1) if a not in s else open(p, "w", encoding="latin-1").write(s.replace(a, b, 1))' \
        "$tree/fs/ofsj/$file" "$from" "$to" \
        || { bad "mutant '$name': pattern gone from $file, update the counter-proof"; return; }
    sweep "$tree" > "$tree/out.txt" 2>&1
    if [ $? -eq 1 ]; then
        ok "mutant '$name' is caught: $(tr '\n' ' ' < "$tree/out.txt")"
    else
        bad "mutant '$name' is NOT caught"
        sed 's/^/        /' "$tree/out.txt" | head -12
    fi
}

mutant "journal reused after a failed checkpoint" jstate.fi \
    'return g(state, J_ABORT) != 0' 'return false'
mutant "flush result ignored" jcommit.fi \
    'return flushed && !blk.lost_since(mark)' 'return true'
mutant "write-behind losses ignored" jcommit.fi \
    'return flushed && !blk.lost_since(mark)' 'return flushed'
mutant "failed replay discards the journal" jreplay.fi \
    '|| !apply(state, n) {' '|| (!apply(state, n) && false) {'

echo "JFAULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
