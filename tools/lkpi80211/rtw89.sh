#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. compat/linuxkpi/flags.sh
DRIVER=rtw89
RATCHET=compat/linuxkpi/units/$DRIVER.ratchet
cached="${LINUXKPI_CACHE:-/root/lkpi-src/dl612}/linux-6.12.101.tar.xz"
[ -z "${LINUXKPI_TARBALL:-}" ] && [ -f "$cached" ] && export LINUXKPI_TARBALL="$cached"
field() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); v=d[sys.argv[2]]; print(len(v) if isinstance(v,list) else v)' "$1" "$2"; }
limit() { sed -n "s/^$1=//p" "$RATCHET"; }
fin() { echo "LKPI-RTW89: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
zero_hash() { sed "s/$1/0000000000000000000000000000000000000000000000000000000000000000/" compat/linuxkpi/sources.tsv; }

tree=$(bash compat/linuxkpi/fetch.sh $DRIVER "$D/f" 2>"$D/f.err")
[ -n "$tree" ] && [ -f "$tree/rtw8852be.c" ] && ok "fetch: rtw89 tree from the pinned 6.12.101 tarball, tree sha256 verified" || { bad "fetch tree"; cat "$D/f.err"; fin; }
zero_hash face8b4b64ddc45325a814b10a98ac8a50881712bfd8dad87d492f9155ada41f > "$D/bad.tsv"
LKPI_SOURCES="$D/bad.tsv" bash compat/linuxkpi/fetch.sh $DRIVER "$D/f-bad" >/dev/null 2>&1; [ $? -eq 3 ] && ok "counter-proof: wrong tree hash rejected (driver code is never patched)" || bad "counter-proof: wrong tree hash accepted"
[ "$(git ls-files 'drivers/*' '*/rtw89/*' | wc -l)" -eq 0 ] && ok "repo tracks no Linux driver file" || bad "repo tracks Linux driver files"
# The store binds by the manifest match lines only: every id of the Linux table must be listed,
# otherwise a variant (10ec:b85b) boots with the driver on the stick but never probed.
tree_ids() { grep -o 'PCI_DEVICE(PCI_VENDOR_ID_REALTEK, 0x[0-9a-f]*)' "$1" | sed 's/.*0x\([0-9a-f]*\))/pci 10ec:\1/' | sort; }
MATCH_FILE=compat/linuxkpi/units/$DRIVER.match
ids=$(tree_ids "$tree/rtw8852be.c")
[ -n "$ids" ] && [ "$ids" = "$(sort "$MATCH_FILE")" ] && ok "package match list = pinned rtw8852be id table: $(echo $ids)" || bad "package match list differs from the pinned id table: tree '$(echo $ids)' vs $MATCH_FILE"
[ "$ids" != "$(grep -v b85b "$MATCH_FILE" | sort)" ] && ok "counter-proof: a match list without 10ec:b85b is caught" || bad "counter-proof: id parity blind to a dropped id"

FW_FILE=$(bash compat/linuxkpi/fetch.sh fw-rtw8852b "$D/fw" 2>"$D/fw.err")
if [ -f "$FW_FILE" ]; then
    ok "fetch: rtw8852b_fw-1.bin from the pinned linux-firmware tag, sha256 verified"
    zero_hash 5b68415e3bfe72715d63a70703d4471b04b5475b8ff69cfdc8cdf48233cd5d3a > "$D/badfw.tsv"
    LKPI_SOURCES="$D/badfw.tsv" bash compat/linuxkpi/fetch.sh fw-rtw8852b "$D/fw-bad" >/dev/null 2>&1; [ $? -eq 3 ] && ok "counter-proof: wrong firmware hash rejected" || bad "counter-proof: wrong firmware hash accepted"
else
    echo "LKPI-RTW89: skipped, firmware not fetchable from sources.tsv"; cat "$D/fw.err"; exit 0
fi

if bash compat/linuxkpi/treeprobe.sh $DRIVER "$D/r.json" > "$D/r.txt" 2>&1; then
    ok "probe: $(tail -1 "$D/r.txt")"
    u=$(field "$D/r.json" units_ok); h=$(field "$D/r.json" headers_missing); n=$(field "$D/r.json" undefined)
    [ "$u" -ge "$(limit units_ok_min)" ] && ok "ratchet: units compiling $u >= $(limit units_ok_min)" || bad "ratchet: units compiling $u < $(limit units_ok_min)"
    [ "$h" -le "$(limit headers_missing_max)" ] && ok "ratchet: headers missing $h <= $(limit headers_missing_max)" || bad "ratchet: headers missing $h > $(limit headers_missing_max)"
    [ "$n" -le "$(limit undefined_max)" ] && ok "ratchet: undefined symbols $n <= $(limit undefined_max)" || bad "ratchet: undefined symbols $n > $(limit undefined_max)"
else
    bad "probe run"; tail -5 "$D/r.txt"
fi
cp -r compat/linuxkpi/shim "$D/shim-minus"; rm "$D/shim-minus/include/linux/iopoll.h"
if LKPI_SHIM="$D/shim-minus" bash compat/linuxkpi/treeprobe.sh $DRIVER "$D/m.json" > "$D/m.txt" 2>&1; then
    [ "$(field "$D/m.json" headers_missing)" -gt "$(limit headers_missing_max)" ] && ok "counter-proof: shim without linux/iopoll.h trips the ratchet" || bad "counter-proof: ratchet blind to a removed header"
else
    ok "counter-proof: shim without linux/iopoll.h fails the probe build"
fi
cp -r compat/linuxkpi/shim "$D/shim-nopci"; sed -i '/^int pci_enable_device/,/^}/d' "$D/shim-nopci/src/wifi_pci.c"
if LKPI_SHIM="$D/shim-nopci" bash compat/linuxkpi/treeprobe.sh $DRIVER "$D/p.json" > "$D/p.txt" 2>&1; then
    [ "$(field "$D/p.json" undefined)" -gt "$(limit undefined_max)" ] && ok "counter-proof: shim without pci_enable_device leaves an undefined symbol" || bad "counter-proof: ratchet blind to a removed shim function"
else
    ok "counter-proof: shim without pci_enable_device fails the probe build"
fi

RTW_FW_FILE="$FW_FILE" bash compat/linuxkpi/rtwmod.sh "$D/m" > "$D/mod.txt" 2>&1 && ok "rtw89 (26 units) and shim build, closure ok, modules signed" || { bad "module build"; tail -5 "$D/mod.txt"; fin; }
FW_LINE=$(cat "$D/m/rtw89.fw")
PK=$(bash compat/linuxkpi/wifipack.sh "$D/m/linuxkpiwifi.omod" "$D/m/rtw89.omod" "$D/pk" lkpi-rtw89 "$(cat "$MATCH_FILE")" "$FW_LINE" 2>"$D/pack.txt")
[ -f "$PK/driver.inf" ] && ok "store package lkpi-rtw89 built" || { bad "package"; cat "$D/pack.txt"; fin; }
has "$PK/driver.inf" "match=pci 10ec:b852" "manifest matches PCI 10ec:b852"
has "$PK/driver.inf" "match=pci 10ec:b85b" "manifest matches PCI 10ec:b85b (RTL8852BE variant)"
has "$PK/driver.inf" "fw=$FW_LINE" "manifest pins the firmware by sha256"
has "$PK/driver.inf" "tier=compat" "manifest tier is compat"
mkdir -p "$D/mut"; objcopy --redefine-sym pci_iomap=pci_iomap_gone "$D/m/rtw89.o" "$D/mut/rtw89.o"
python3 -I compat/linuxkpi/closure.py --header compat/linuxkpi/shim/include/osum/osum_if.h --ksym kernel/lib/ksym.fi "$D/m/linuxkpiwifi.o" "$D/mut/rtw89.o" > "$D/mut.txt" 2>&1 && bad "counter-proof: closure accepts a driver with a missing shim symbol" || ok "counter-proof: closure rejects a driver whose shim symbol is gone"
fin
