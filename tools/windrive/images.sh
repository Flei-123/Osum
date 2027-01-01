#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/windrive/images.sh -- sourced by run.sh and mkdisk.sh.
# BitLocker test images written by Windows (cryptsetup test suite), fetched at run time.
IMAGES_URL=https://gitlab.com/cryptsetup/cryptsetup/-/raw/main/tests/bitlk-images.tar.xz
IMAGES_SHA=68bf5669f777668112d497234ebe2166b5feaf0e33b206b095b917f82937bd30
# field <image name> <key>: a value from images.conf
field() { awk -v s="[bitlk-$1]" -v k="$2=" '$0==s{f=1;next} /^\[/{f=0} f&&index($0,k)==1{print substr($0,length(k)+1)}' "$W/bitlk/bitlk-images/images.conf"; }
