#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

usage() { die "usage: swap.sh <image.img|image.img.xz> | --kernel osum.mb [--root root.img] [--restart]"; }

RESTART=0
KERNEL=""
ROOT=""
SOURCE=""
while [ $# -gt 0 ]; do
    case $1 in
        --kernel) KERNEL=$2; shift ;;
        --root) ROOT=$2; shift ;;
        --restart) RESTART=1 ;;
        *) SOURCE=$1 ;;
    esac
    shift
done

install_image() {
    local target=$IMAGE_DIR/$(basename "${1%.xz}")
    case $1 in
        *.xz) xz -dc "$1" > "$target" ;;
        *) cp -f --reflink=auto "$1" "$target" ;;
    esac
    ln -sfn "$target" "$IMAGE_DIR/current.img"
}

patch_kernel() {
    local base target
    base=$(readlink -f "$IMAGE_DIR/current.img")
    target=$IMAGE_DIR/patched-$(date +%H%M%S).img
    cp --reflink=auto "$base" "$target"
    mcopy -o -i "$target@@$ESP_OFFSET" "$KERNEL" ::/osum.mb || die "kernel copy failed"
    [ -z "$ROOT" ] || mcopy -o -i "$target@@$ESP_OFFSET" "$ROOT" ::/root.img || die "root copy failed"
    ln -sfn "$target" "$IMAGE_DIR/current.img"
}

mkdir -p "$IMAGE_DIR"
if [ -n "$KERNEL" ]; then patch_kernel; elif [ -n "$SOURCE" ]; then install_image "$SOURCE"; else usage; fi
log "current image: $(readlink -f "$IMAGE_DIR/current.img")"
if [ "$RESTART" = 1 ]; then
    "$BENCH_DIR/stop.sh"
    "$BENCH_DIR/start.sh" "${START_ARGS:---display none}"
fi
