#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kmsclient/run.sh -- gate kmsclient: the KMS client reports its CPU writes after its last commit, at start and on hotplug
# (otherwise i915 leaves the built-in panel in self refresh on a stale picture). Host test of the real kms_client.c with negative
# controls; what the hardware does with the report is measured on the device only.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin KMSCLIENT
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
SHIM=compat/linuxkpi/shim
SRC=$SHIM/drmrt/kms_client.c

for h in drm/drm_client.h drm/drm_device.h drm/drm_drv.h drm/drm_file.h drm/drm_fourcc.h drm/drm_framebuffer.h \
    drm/drm_mode_config.h drm/drm_modes.h linux/err.h linux/slab.h linux/types.h linux/iosys-map.h osum/osum_if.h; do
    mkdir -p "$D/include/$(dirname "$h")"
    echo '#include "fake_drm.h"' > "$D/include/$h"
done

# run <dir of kms_client.c>: 0 = built and every flow reported last.
run() {
    cc -Wall -Werror -I "$D/include" -I tools/kmsclient -I "$SHIM/include" -I "$1" tools/kmsclient/client_test.c -o "$D/t" \
        > "$D/o.txt" 2>&1 && "$D/t" > "$D/o.txt" 2>&1
}
run "$SHIM/drmrt" && ok "client: $(grep -c '^OK ' "$D/o.txt") flows report after their last commit" || { bad "client"; cat "$D/o.txt"; }

mutate() {
    mkdir -p "$D/$1"
    sed "$2" "$SRC" > "$D/$1/kms_client.c"
    if cmp -s "$SRC" "$D/$1/kms_client.c"; then bad "control $1: the sed changed nothing"
    elif run "$D/$1"; then bad "control $1: test stays green"
    elif grep -q '^FAIL ' "$D/o.txt"; then ok "control $1: test goes red"
    else bad "control $1: the mutant does not run"; head -5 "$D/o.txt"; fi
}
# no report at all; the report before the mirror commit (the old order); a hotplug that skips the last step.
mutate silent  's/return lkpi_intel_front_writes(&kms->client, kms->screen.client_buffer->gem);/return 0;/'
mutate early   's/^\tif (modeset \&\& !lkpi_kms_mirror/\tlkpi_intel_front_writes(\&kms->client, kms->screen.client_buffer->gem);\n&/; s/return lkpi_intel_front_writes(&kms->client, kms->screen.client_buffer->gem);/return 0;/'
mutate hotplug 's/ret = settle(kms, ret ? NULL : modeset);/if (!ret \&\& !lkpi_kms_mirror(client, modeset, kms->screen.client_buffer->fb))\n\t\tlkpi_kms_cursor_attach(client, kms->crtc);/'

summary_emit "$pass" "$fail" 4
