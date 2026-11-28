#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FIRNLIB="$ROOT/lib" "$FIRNC" --profile=app tools/netstatus/host.fi -o "$T/host" > "$T/build.txt" 2>&1 \
    || { echo "FAIL  build host"; grep -v '^warning' "$T/build.txt" | head -20; exit 1; }
cd "$T"
printf 'state=online\nmode=wlan\nconf=ok\nlink=1\nip=192.168.178.141\nmask=255.255.255.0\ngateway=192.168.178.1\nreason=\n' > online.txt
printf 'state=failed\nmode=wlan\nconf=ok\nlink=1\nip=169.254.10.1\nmask=255.255.0.0\ngateway=0.0.0.0\nreason=wlan-needs-password\n' > needpw.txt
printf 'state=nolink\nmode=dhcp\nconf=missing\nlink=0\nip=0.0.0.0\nmask=0.0.0.0\ngateway=0.0.0.0\nreason=\n' > nolink.txt
printf 'state=addressing\nmode=dhcp\nconf=ok\nlink=1\nip=0.0.0.0\nmask=0.0.0.0\ngateway=0.0.0.0\nreason=\n' > addressing.txt
printf 'state=local\nmode=dhcp\nconf=ok\nlink=1\nip=169.254.77.2\nmask=255.255.0.0\ngateway=0.0.0.0\nreason=\n' > local.txt
printf 'state=banana\nmode=dhcp\n' > garbage.txt
: > empty.txt
"$T/host" > "$T/out.txt"; prc=$?
grep '^FAIL' "$T/out.txt" | head -20
checks=$(sed -n "s/^checks=\([0-9]*\) fails=.*/\1/p" "$T/out.txt")
fails=$(sed -n "s/^checks=.* fails=\([0-9]*\)/\1/p" "$T/out.txt")
echo "NETSTATUS: ${checks:-0} passed, ${fails:-1} failed"
[ "$prc" = 0 ]
