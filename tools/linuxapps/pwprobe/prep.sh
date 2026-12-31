#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/pwprobe/prep.sh <workdir> -- Alpine root with the PipeWire daemon and a GStreamer video
# source/sink, plus the mkroot spec <workdir>/fxrun/spec.txt. Needs net and root (chroot).
set -euo pipefail
WD=${1:?workdir}; HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$WD/root" "$WD/fxrun"
tar -xzf /root/fremdquellen/alpine-minirootfs-3.24.2-x86_64.tar.gz -C "$WD/root"
cp /etc/resolv.conf "$WD/root/etc/resolv.conf"
timeout 600 chroot "$WD/root" /sbin/apk add --no-cache pipewire pipewire-tools gst-plugin-pipewire gstreamer-tools gst-plugins-base > "$WD/apk.log"
python3 -I "$HERE/../mkroot.py" "$WD/root" "$WD/fxrun/spec.txt" --base --tree /usr/bin --tree /usr/lib \
    --tree /usr/share/pipewire --tree /usr/libexec --tree /lib
