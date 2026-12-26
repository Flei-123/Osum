#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate mesaintel: Mesa 26.1.6 iris (gallium) + anv (Vulkan) build and package in the Alpine root, and every i915 ioctl they
# issue exists in the uAPI header of the pinned Linux tree that the i915 ladder builds (nothing runs on a GPU).
# Usage: heavy bash tools/mesa/intelprobe.sh   (needs network for apk; ~30-60 min; HEAVY_TIMELIMIT=120)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin MESAINTEL
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
MESA=${MESA_SOURCES:-/root/fremdquellen}/mesa-26.1.6.tar.xz
cached="${LINUXKPI_CACHE:-/root/lkpi-src/dl612}/linux-6.12.101.tar.xz"
[ -z "${LINUXKPI_TARBALL:-}" ] && [ -f "$cached" ] && export LINUXKPI_TARBALL="$cached"
report_field() { sed -n "s/^$1 //p" "$D/report.txt" | head -1; }

tree=$(bash compat/linuxkpi/fetch.sh drmtree "$D/f" 2>"$D/f.err")
header="$tree/include/uapi/drm/i915_drm.h"
[ -f "$header" ] && ok "pinned tree fetched (hash verified)" || { bad "fetch drmtree"; cat "$D/f.err"; summary_emit "$pass" "$fail"; exit 1; }

out=$(python3 -I tools/mesa/uapicheck.py "$MESA" "$header"); rc=$?
[ $rc -eq 0 ] && ok "uAPI: $out" || bad "uAPI: $out"
grep -v 'define DRM_IOCTL_I915_GEM_EXECBUFFER2[[:space:]]' "$header" > "$D/i915_drm_cut.h"
python3 -I tools/mesa/uapicheck.py "$MESA" "$D/i915_drm_cut.h" > "$D/cut.txt"; [ $? -eq 1 ] && grep -q 'missing DRM_IOCTL_I915_GEM_EXECBUFFER2' "$D/cut.txt" \
    && ok "counter-proof: a header without EXECBUFFER2 is reported" || bad "counter-proof: the missing ioctl went unnoticed"

MESA_REPORT="$D/report.txt" bash tools/mesa/build.sh "$D/out" > "$D/build.log" 2>&1 \
    && ok "iris + anv build and package in the Alpine root" || { bad "Mesa Intel build"; tail -30 "$D/build.log"; summary_emit "$pass" "$fail"; exit 1; }
[ "$(report_field icd_entry)" = 1 ] && ok "libvulkan_intel.so exports vk_icdGetInstanceProcAddr" || bad "no ICD entry point in libvulkan_intel.so"
[ "$(report_field iris_objects)" -ge 50 ] 2>/dev/null && ok "iris objects built: $(report_field iris_objects)" || bad "iris objects missing"
[ "$(report_field anv_objects)" -ge 50 ] 2>/dev/null && ok "anv objects built: $(report_field anv_objects)" || bad "anv objects missing"
[ -f "$D/out/mesa-26.1.6/root/usr/lib/libvulkan_intel.so" ] && ! grep -q libLLVM "$D/out/mesa-26.1.6/needed.txt" \
    && ok "the package holds anv and nothing needs libLLVM" || bad "package without anv, or libLLVM is a dependency"
grep '^needed\|^lib ' "$D/report.txt"
summary_emit "$pass" "$fail"
