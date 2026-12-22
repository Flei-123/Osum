#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate lkpipci: host test of the shared linuxkpi PCI runtime (pci_dev.c, pci_platform.c, pci_power.c, pci_link.c) plus mutants.
set -uo pipefail
cd "$(dirname "$0")/../.."
. compat/linuxkpi/flags.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "OK    $1"; }
bad() { fail=$((fail+1)); echo "FAIL  $1"; }
PCI_SOURCES="pci_dev pci_platform pci_power pci_link"
# A mutated settle loop may spin forever on a stalled clock; the time limit counts that as rejected.
MUTANT_SECONDS=10

build() { # <shim dir> <out>
    local shim=$1 out=$2 n objs=()
    lkpi_flags "$shim"
    for n in $PCI_SOURCES; do
        "$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$shim/src/$n.c" -o "$out.$n.o" || return 1
        objs+=("$out.$n.o")
    done
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" -I"$shim/src" -c compat/linuxkpi/hosttest/pci_harness.c -o "$out.harness.o" || return 1
    "$LKPI_CC" -static -nostdlib -no-pie -o "$out" "$out.harness.o" "${objs[@]}"
}

if build compat/linuxkpi/shim "$T/pci" > "$T/pci.build" 2>&1; then
    "$T/pci" > "$T/pci.out"; rc=$?
    grep 'FAIL' "$T/pci.out" | head -10
    [ "$rc" = 0 ] && ok "pci runtime: $(grep 'result' "$T/pci.out")" || bad "pci runtime: $(grep 'result' "$T/pci.out")"
else
    bad "pci harness build"; head -20 "$T/pci.build"
fi

mutant() { # <name> <file under shim/src> <from> <to>
    local name=$1 file=$2 from=$3 to=$4 m="$T/m-$1"
    cp -r compat/linuxkpi/shim "$m"
    python3 -I -c 'import sys; s=open(sys.argv[1]).read(); assert sys.argv[2] in s; open(sys.argv[1],"w").write(s.replace(sys.argv[2], sys.argv[3], 1))' \
        "$m/src/$file" "$from" "$to" || { bad "mutant $name: pattern missing"; return; }
    if build "$m" "$T/pci-$name" > "$T/pci-$name.build" 2>&1 && ! timeout "$MUTANT_SECONDS" "$T/pci-$name" > "$T/pci-$name.out" 2>&1; then
        ok "mutant $name rejected ($(grep -c 'FAIL' "$T/pci-$name.out") checks red)"
    else
        bad "mutant $name not rejected"
    fi
}
mutant d3nosettle pci_power.c "if (target == PCI_D3hot || (ctrl" "if (0 && (ctrl"
mutant d3cold pci_power.c "state > PCI_D3hot ? PCI_D3hot : state" "state"
mutant rewrite pci_power.c "== target)
		return 0;" "== target + 9)
		return 0;"
mutant restoreorder pci_power.c "for (i = LKPI_PCI_SAVED_DWORDS - 1; i >= 0; i--)" "for (i = 0; i < LKPI_PCI_SAVED_DWORDS; i++)"
mutant pmeflag pci_power.c "ctrl | LKPI_PCI_PM_CTRL_PME_ENABLE" "ctrl"
mutant pmecap pci_power.c "if (enable && !(cap & LKPI_PCI_PM_CAP_PME_D3HOT))" "if (0)"
mutant trpnd pci_power.c "return !(status & LKPI_PCI_EXP_DEVSTA_TRPND);" "return true;"
mutant absent pci_power.c "return vendor != LKPI_PCI_VENDOR_ABSENT;" "return true;"
mutant linkenc pci_link.c "{ 0, 2000, 4000," "{ 0, 2500, 5000,"
mutant lnkwidth pci_link.c "#define LKPI_PCI_EXP_LNKSTA_NLW_SHIFT 4" "#define LKPI_PCI_EXP_LNKSTA_NLW_SHIFT 3"
mutant aspm pci_link.c "return ctrl & PCI_EXP_LNKCTL_ASPMC;" "return false;"
mutant capwalk pci_dev.c "pos = (header >> 8) & 0xfcU;" "pos = 0;"
mutant bridgewrite pci_dev.c "if (lkpi_pci_is_platform(dev))
		return -EPERM;" "if (0)
		return -EPERM;"
mutant bridgeread pci_dev.c "return lkpi_pci_platform_dword(dev->devfn, offset);" "return (u32)k_pcicfg_read(offset);"
mutant stalewindow pci_platform.c "	chipset_read = NULL;
" ""

echo "LKPIPCI: $pass passed, $fail failed"
[ "$fail" = 0 ]
