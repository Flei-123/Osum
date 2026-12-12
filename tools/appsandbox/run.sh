#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/appsandbox/run.sh -- file sandbox bypass matrix in QEMU (docs/APP-RECHTE-ENERGIE.md section 9).
#   bash tools/appsandbox/run.sh              gate: every row of cases.txt must show its expected verdict + mutants
#   MEASURE=1 bash tools/appsandbox/run.sh    measurement: print expected/actual per row, never fail on a row
# A confined app (`box`: sandbox=files, no fs.home) makes one call per row through `apprights tryfs`.
# Counter-probes: (a) confinement disabled in lib/apprights/fspolicy.fi -> escapes work, (b) link/chmod refusal disabled
# -> links, chmod, chown, chroot work, (c) per-pid /proc rule disabled -> the unlabelled parent's /proc entry is readable,
# (d) exec path check disabled -> a program in another app's folder runs.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0; gaps=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
TMPD=$(mktemp -d)
FSP=lib/apprights/fspolicy.fi
APPFS=kernel/ipc/appfs.fi
EXEC=kernel/sys/sysproc/sysprocexec.fi
mkdir -p "$TMPD/orig"
for f in "$FSP" "$APPFS" "$EXEC"; do cp "$f" "$TMPD/orig/$(echo "$f" | tr / _)"; done
restore() { for f in "$FSP" "$APPFS" "$EXEC"; do cp "$TMPD/orig/$(echo "$f" | tr / _)" "$f"; done; }
trap 'restore; rm -rf "$TMPD"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
CASES=${CASES:-tools/appsandbox/cases.txt}
grep -v '^#' "$CASES" > "$TMPD/cases.tsv"
NCASES=$(wc -l < "$TMPD/cases.tsv")
mkdir -p "$TMPD/bin" "$TMPD/bd"
PROGS="sh cat echo apprights"
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 \
    && ok "programs build" || { bad "build"; head -20 "$TMPD/b.txt"; echo "APPSANDBOX: $pass passed, $fail failed"; exit 1; }
printf 'name=Box\ninfo=confined\nperm=notify\nsandbox=files\n' > "$TMPD/bd/box.info"
printf 'name=Plain\ninfo=no sandbox line\nperm=notify\n' > "$TMPD/bd/plain.info"
printf 'top secret\n' > "$TMPD/secret.txt"; printf 'note\n' > "$TMPD/note.txt"; printf 'other\n' > "$TMPD/other.txt"

# guest script: one `apprights tryfs` line per case, in file order
{
    echo "echo ==LOAD=="; echo "apprights load"; echo "echo ==CASES=="
    n=0
    while IFS='|' read -r mode app path path2 _expect _why; do
        n=$((n+1)); echo "echo ==ROW$n=="
        echo "apprights tryfs $mode $app $path $path2"
    done < "$TMPD/cases.tsv"
    echo "echo ==END=="
} > "$TMPD/s1.sh"

mkimg() {
    bash tools/mkfsfi/mkfs.sh build "$TMPD/d.img" 20000 /lib/ \
        "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
        /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ /apps/ /data/ /data/box/ /data/other/ /home/ /home/user/ \
        "/etc/secret.txt=$TMPD/secret.txt" "/home/user/note.txt=$TMPD/note.txt" "/data/other/x.txt=$TMPD/other.txt" \
        "/data/box/echo=$TMPD/bin/echo.elf" "/data/other/echo=$TMPD/bin/echo.elf" "/home/user/prog=$TMPD/bin/echo.elf" \
        /apps/box.osp/ /apps/plain.osp/ \
        "/apps/box.osp/INFO=$TMPD/bd/box.info" "/apps/plain.osp/INFO=$TMPD/bd/plain.info" \
        $(for p in $PROGS; do echo "/bin/$p=$TMPD/bin/$p.elf"; done) \
        "/t/s1.sh=$TMPD/s1.sh" > "$TMPD/mkfs.txt" 2>&1 || tail -3 "$TMPD/mkfs.txt"
}
runvm() { # kernel tag
    mkimg
    timeout 170 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$1" -m 512 \
        -append "osum vfs script=sh /t/s1.sh;exit" \
        -serial "file:$TMPD/$2.raw" -display none -no-reboot \
        -drive "file=$TMPD/d.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$TMPD/$2.raw" \
        | awk -v n="$NCASES" '/^==ROW[0-9]+==/{r=substr($0,6)+0; v[r]="NONE"; next} /^tryfs: /{v[r]=substr($0,8)} END{for(i=1;i<=n;i++) print (i in v)?v[i]:"NONE"}' > "$TMPD/$2.v"
}
build_kernel() { # tag
    ./tools/build-kernel.sh "$TMPD/$1.img" --stufe 0 > "$TMPD/$1.txt" 2>&1 \
        && ok "$1 kernel builds" || { bad "$1 kernel"; tail -8 "$TMPD/$1.txt"; return 1; }
}
# compare the verdict list of run $1 with the expected column; print one line per row
judge() { # tag
    local got="$TMPD/$1.v" n=0 line
    [ "$(wc -l < "$got")" = "$NCASES" ] || { bad "$1: expected $NCASES verdict lines, got $(wc -l < "$got")"; cat "$got" | tr '\n' ' '; echo; return 1; }
    while IFS='|' read -r mode app path path2 expect why; do
        n=$((n+1)); line=$(sed -n "${n}p" "$got")
        if [ "$line" = "$expect" ]; then ok "$mode $app $path $path2 -> $expect ($why)"
        elif [ -n "${MEASURE:-}" ]; then gaps=$((gaps+1)); printf '  GAP   %s %s %s %s: expected %s, got %s (%s)\n' "$mode" "$app" "$path" "$path2" "$expect" "$line" "$why"
        else bad "$mode $app $path $path2: expected $expect, got $line ($why)"; fi
    done < "$TMPD/cases.tsv"
}
# mutant verdict of row `mode app path` (first match)
mutant_row() { # tag mode app path
    local n; n=$(awk -F'|' -v m="$2" -v a="$3" -v p="$4" '$1==m && $2==a && $3==p {print NR; exit}' "$TMPD/cases.tsv")
    sed -n "${n}p" "$TMPD/$1.v"
}

build_kernel k0 || { echo "APPSANDBOX: $pass passed, $fail failed"; exit 1; }
runvm "$TMPD/k0.img" main
judge main

[ -n "${MEASURE:-}" ] && { echo "APPSANDBOX (measure): $pass rows as expected, $gaps gaps"; exit 0; }

mutate() { # file python-snippet-old python-new
    python3 -I - "$1" "$2" "$3" <<'PYEOF'
import sys
p, old, new = sys.argv[1:4]
s = open(p, encoding='latin-1').read()
assert s.count(old) == 1, "anchor missing: " + old
open(p, 'w', encoding='latin-1', newline='').write(s.replace(old, new, 1))
PYEOF
}

# (a) no confinement at all
mutate "$FSP" "fn confined_app(label: u64) -> u64 {" "fn confined_app(label: u64) -> u64 {
    return 0" && build_kernel ka && { restore; runvm "$TMPD/ka.img" ka
    [ "$(mutant_row ka read box /etc/secret.txt)" = OK ] && ok "(a) COUNTER-PROBE: without confinement /etc/secret.txt is readable" || bad "(a) read: $(mutant_row ka read box /etc/secret.txt)"
    [ "$(mutant_row ka mkdir box /etc/d)" = OK ] && ok "(a) COUNTER-PROBE: without confinement mkdir /etc/d works" || bad "(a) mkdir: $(mutant_row ka mkdir box /etc/d)"
    [ "$(mutant_row ka write box /etc/new.txt)" = OK ] && ok "(a) COUNTER-PROBE: without confinement a file can be created in /etc" || bad "(a) write: $(mutant_row ka write box /etc/new.txt)"; }
restore

# (b) links, chmod, chown, chroot not refused
mutate "$FSP" "fn link_ok(label: u64) -> bool {" "fn link_ok(label: u64) -> bool {
    return true" && build_kernel kb && { restore; runvm "$TMPD/kb.img" kb
    [ "$(mutant_row kb hardlink box /etc/secret.txt)" != DENY ] && ok "(b) COUNTER-PROBE: without the link refusal a hard link of /etc/secret.txt gets through" || bad "(b) hardlink still DENY"
    [ "$(mutant_row kb chmod box /data/box/f2)" != DENY ] && ok "(b) COUNTER-PROBE: without the refusal chmod gets through" || bad "(b) chmod still DENY"; }
restore

# (c) per-pid /proc rule off
mutate "$APPFS" "fn proc_ok(state: u64, t: u64, path: u64) -> bool {" "fn proc_ok(state: u64, t: u64, path: u64) -> bool {
    return true" && build_kernel kc && { restore; runvm "$TMPD/kc.img" kc
    [ "$(mutant_row kc procparent box -)" = OK ] && ok "(c) COUNTER-PROBE: without the per-pid rule the unlabelled parent's /proc entry is readable" || bad "(c) procparent: $(mutant_row kc procparent box -)"; }
restore

# (d) exec path check off
mutate "$EXEC" "if !appfs.read_ok(state, me, name) {" "if false {" && build_kernel kd && { restore; runvm "$TMPD/kd.img" kd
    [ "$(mutant_row kd exec box /data/other/echo)" = EXECRAN ] && ok "(d) COUNTER-PROBE: without the exec check a program in another app's folder runs" || bad "(d) exec: $(mutant_row kd exec box /data/other/echo)"; }
restore

echo "APPSANDBOX: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
