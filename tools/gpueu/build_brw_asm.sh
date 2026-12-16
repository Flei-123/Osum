#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds Mesa's Intel EU assembler and disassembler from a pinned Mesa release and installs them as
# $GPUEU_BIN/brw_asm and $GPUEU_BIN/brw_disasm. Mesa 22.3.6 (the first build here) aborts on every Gen12
# instruction, so the pin is a release whose assembler handles Tiger Lake (-g tgl).
# Run heavy: /root/jarvis/bin/heavy bash tools/gpueu/build_brw_asm.sh
set -euo pipefail
MESA_VERSION=${MESA_VERSION:-24.2.8}
GPUEU_BIN=${GPUEU_BIN:-/root/jarvis/data/gpueu/bin}
WORK=${GPUEU_WORK:-$(mktemp -d)}
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$GPUEU_BIN"
cd "$WORK"
python3 -m venv venv
. venv/bin/activate
pip install -q meson mako pyyaml packaging
curl -sfL -o mesa.tar.xz "https://archive.mesa3d.org/mesa-${MESA_VERSION}.tar.xz"
tar xf mesa.tar.xz
cd "mesa-${MESA_VERSION}"
# Only the Intel tools: no drivers, no window system, no LLVM. libdrm comes from the meson wrap when the host has none.
meson setup build -Dgallium-drivers= -Dvulkan-drivers= -Dglx=disabled -Dplatforms= -Degl=disabled -Dgbm=disabled \
    -Dllvm=disabled -Dtools=intel -Dbuild-tests=false -Dopengl=false -Dgles1=disabled -Dgles2=disabled \
    -Dshared-glapi=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled -Dzstd=disabled \
    -Dvideo-codecs= -Dosmesa=false -Dgallium-opencl=disabled
targets=$(ninja -C build -t targets all | sed -n -E 's/^([^:]*\/(brw|i965)_(asm|disasm)):.*/\1/p')
[ -n "$targets" ] || { echo "build_brw_asm: no assembler target in Mesa ${MESA_VERSION}" >&2; exit 1; }
# shellcheck disable=SC2086
ninja -C build $targets
for t in $targets; do
    install -m 0755 "build/$t" "$GPUEU_BIN/$(basename "$t")"
done
ls -la "$GPUEU_BIN"
