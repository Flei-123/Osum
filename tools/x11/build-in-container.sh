#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Runs inside the Debian 13 container of build.sh: /src = satellite sources, /probe = probe sources, /out = result.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends ca-certificates rustc cargo pkg-config clang libclang-dev gcc libc6-dev \
    libxcb1-dev libxcb-cursor-dev libxcb-composite0-dev libxcb-randr0-dev libxcb-res0-dev libxcb-shape0-dev \
    libxcb-render0-dev libgtk2.0-dev libgtk-3-dev > /dev/null
rustc --version
cd /src
CARGO_HOME=/tmp/cargo cargo build --release --locked --target-dir /tmp/target
install -m 755 /tmp/target/release/xwayland-satellite /out/xwayland-satellite
strip --strip-all /out/xwayland-satellite
for gtk in 2 3; do
    # shellcheck disable=SC2046
    gcc -O2 -Wno-deprecated-declarations -o /out/clipprobe-gtk$gtk /probe/clipprobe.c \
        $(pkg-config --cflags --libs "gtk+-$gtk.0")
done
chown -R "${OWNER:-0:0}" /out
