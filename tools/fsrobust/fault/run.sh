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

echo "JFAULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
