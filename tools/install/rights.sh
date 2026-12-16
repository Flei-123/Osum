#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   bash tools/install/rights.sh [outdir]
#   A normal user (uid 1000, like the signed-in user of the Dell stick) installs onto an AHCI disk.
#   Case 1: /bin/install is setuid root (default image) -> the install succeeds.
#   Case 2: counter-proof, image built with NOSUID=1 -> open fails with EACCES and says why, disk untouched.
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${OUT:-$(mktemp -d /root/abbilder/instrights.XXXXXX)}
[ -n "${KEEP:-}" ] || trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT"
export OUT
export OTA_DRIVE=ahci
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
lacks() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' present" || ok "$3"; }

SETUP="mkdir /etc;echo root:x:0:0:root:/:/bin/sh > /etc/passwd;echo tester:x:1000:1000:tester:/:/bin/sh >> /etc/passwd"
run_case() {
    OUT="$OUT" bash tools/install/oneshot.sh "$1" iso "$2" "${3:-900}" > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/$1.txt" 2>/dev/null
}
fresh_disk() {
    rm -f "$OUT/ziel.img"
    head -c $((256 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
    cp -f "$OUT/ziel.img" "$OUT/empty.img"
}

echo "== 1. image with setuid /bin/install"
bash tools/install/build.sh "$OUT" > "$OUT/build.log" 2>&1 || { echo "RIGHTS: build failed"; tail -20 "$OUT/build.log"; exit 1; }
fresh_disk
run_case ok "$SETUP;/bin/su tester -c /bin/id;/bin/su tester -c /bin/install /dev/sda --yes;exit" 900
has "$OUT/ok.txt" "uid=1000" "the shell command runs as uid 1000"
has "$OUT/ok.txt" "install: gpt ok" "normal user: GPT written"
has "$OUT/ok.txt" "install: done" "normal user: install finished"
if command -v sgdisk > /dev/null; then
    sgdisk -v "$OUT/ziel.img" > "$OUT/sgdisk.txt" 2>&1
    grep -q 'No problems found' "$OUT/sgdisk.txt" && ok "sgdisk -v: no problems" || bad "sgdisk -v complains"
fi

fresh_disk
run_case list "$SETUP;/bin/su tester -c /bin/install;exit" 600
has "$OUT/list.txt" "/dev/sda  sectors=" "disk list shows the AHCI disk"
grep -a "/dev/sda  sectors=" "$OUT/list.txt" | grep -aq "writable=yes" && ok "list: /dev/sda writable=yes with setuid" || bad "list: /dev/sda not writable=yes"
grep -a "/dev/ram0  sectors=" "$OUT/list.txt" | grep -aq "writable=no" && ok "list: boot/ram disk writable=no" || bad "list: /dev/ram0 not writable=no"

echo "== 2. counter-proof: image without setuid"
NOSUID=1 bash tools/install/build.sh "$OUT" > "$OUT/build2.log" 2>&1 || { echo "RIGHTS: build 2 failed"; tail -20 "$OUT/build2.log"; exit 1; }
fresh_disk
run_case denied "$SETUP;/bin/su tester -c /bin/install /dev/sda --yes;exit" 600
has "$OUT/denied.txt" "install: cannot open /dev/sda: EACCES (errno 13)" "denial names the errno"
has "$OUT/denied.txt" "install: needs administrator rights (running as uid 1000)" "denial names the reason"
lacks "$OUT/denied.txt" "install: done" "no install without the right"
run_case deniedlist "$SETUP;/bin/su tester -c /bin/install;exit" 600
grep -a "/dev/sda  sectors=" "$OUT/deniedlist.txt" | grep -aq "writable=no" && ok "list: /dev/sda writable=no without setuid" || bad "list: /dev/sda not writable=no without setuid"
cmp -s "$OUT/ziel.img" "$OUT/empty.img" && ok "disk untouched" || bad "disk written without the right"

echo "RIGHTS: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
