#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate for 32-bit x86 user code: compat segments, int $0x80, set_thread_area, modify_ldt, signals
# and the negative security tests. One guest boot per program and CPU count.
#
#   /root/jarvis/bin/heavy bash tools/compat32/run.sh
#   KERNEL=/path/old.mb ...    counter-proof: must fail on a kernel without compat mode
#   KEEP=1 C32_OUT=/dir ...    keep the serial logs
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/kernelbase.sh
. tools/lib/summary.sh
export OSUM_KERNEL_BASE=${OSUM_KERNEL_BASE-$OSUM_PRODUCT_KERNEL_BASE}
export FIRNLIB="$PWD/lib"
HERE=tools/compat32
summary_begin COMPAT32
D=${C32_OUT:-$(mktemp -d)}
mkdir -p "$D/bin" "$D/lib"
trap '[ -n "${KEEP:-}" ] || rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
QEMU=${QEMU_X86:-qemu-system-x86_64}
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
[ -z "${NOKVM:-}" ] || KVM=()
TMO=${TMO:-180}

skip() { summary_note "skipped ($1)"; exit 0; }
for t in musl-gcc "$QEMU"; do command -v "$t" >/dev/null 2>&1 || skip "$t missing"; done
LDREAL=$(readlink -f "${LDSO:-/lib/ld-musl-x86_64.so.1}" 2>/dev/null || true)
[ -r "$LDREAL" ] || LDREAL=/usr/lib/x86_64-linux-musl/libc.so
[ -r "$LDREAL" ] || skip "no musl libc.so"
. tools/unterbau/image.sh   # build_kernel, build_image, boot

PROGRAMS="t_c32seg t_c32switch t_c32signal t_c32sec"
for p in $PROGRAMS; do
    musl-gcc -O1 -static -no-pie -pthread -o "$D/bin/$p" "$HERE/$p.c" "$HERE/code32.S" 2> "$D/$p.cc" \
        || { bad "$p does not build"; head -5 "$D/$p.cc"; }
done
KNEW=${KERNEL:-$D/k.mb}
if [ -z "${KERNEL:-}" ]; then
    build_kernel "$PWD" "$KNEW" || { bad "kernel does not build"; tail -8 "$KNEW.log"; summary_emit "$pass" "$fail"; exit 1; }
fi
build_image "$PWD" "$D/img" || { bad "no disk image"; tail -5 "$D/img/mkfs.txt"; summary_emit "$pass" "$fail"; exit 1; }

# run_one <program> <cpus>
run_one() {
    local p=$1 cpus=$2 suite=${1#t_} ser="$D/$1-$2.ser" line
    SMP=$cpus boot "$KNEW" "$D/img/disk.img" "/bin/$p" "$ser"
    while read -r line; do
        case "$line" in
            *" PASS "*) pass=$((pass+1)) ;;
            *) bad "smp$cpus ${line#T }" ;;
        esac
    done < <(grep -a "^T $suite\." "$ser" 2>/dev/null)
    if grep -aq "^T $suite\.done PASS" "$ser" 2>/dev/null; then
        ok "smp$cpus $suite ran to its end ($(grep -ac "^T $suite\..* PASS " "$ser") checks)"
    else
        bad "smp$cpus $suite did not reach its end"; tail -n 8 "$ser" 2>/dev/null | sed 's/^/        /'
    fi
    ! grep -aqF '*** EXCEPTION' "$ser" 2>/dev/null || bad "smp$cpus $suite: kernel exception"
}
for cpus in 1 4; do
    for p in $PROGRAMS; do run_one "$p" "$cpus"; done
done
summary_emit "$pass" "$fail"
