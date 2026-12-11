#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate "camapp": the Camera app in the guest against the usbredir UVC camera gadget (tools/usbredir/uvcmodel.py).
#   bash tools/camapp/run.sh [live none scales mut]
# MEASURES: preview pixels = the gadget's test frame (YUYV -> XRGB, hash on the serial line), the shutter writes a PNG that decodes back
#   to the same pixels, the thumbnail opens the photo, the resolution flyout switches the stream to 80x60, no camera -> empty page,
#   Try again keeps it; screenshots at scale 1 / 1.5 / 2 (kept with CAMAPP_KEEP=<dir>); a mutant tree (opaque alpha removed) turns the pixel checks red.
# DOES NOT MEASURE: real silicon (Surface 045e:0990), MJPEG decoding of a real camera (the gadget's MJPEG frame is filler), the busy page.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/pidkill.sh
ROOT=$(pwd)
PARTS=${*:-live none scales mut}
OUT=$(mktemp -d)
trap 'osum_kill_children $$; [ -n "${CAMAPP_KEEP:-}" ] && mkdir -p "$CAMAPP_KEEP" && cp -r "$OUT"/. "$CAMAPP_KEEP"/ 2>/dev/null; rm -rf "$OUT"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# guest <tree> <outdir> <script> <scale> <mode> <camera: yes|no>
guest() {
    local tree=$1 out=$2 script=$3 scale=$4 mode=$5 cam=$6 qemu="" words="vfs wigapp=/bin/camera"
    # uiscale= only takes whole numbers; 150 percent comes from the monitor size in the EDID (like tools/fracscale)
    if [ "$scale" = 1.5 ]; then scale=1; words="$words edid=$(python3 -I tools/fracscale/edid.py 293 165)"; fi
    mkdir -p "$out"
    if [ "$cam" = yes ]; then
        qemu="-chardev socket,id=cam0,path=$out/cam.sock,server=on,wait=off -device usb-redir,chardev=cam0"
        # usbdev.py gives up after 60 s without the socket and QEMU only creates it after the image build: wait for it here
        ( while [ ! -S "$out/cam.sock" ]; do sleep 0.5; done
          exec python3 -I "$tree/tools/usbredir/usbdev.py" --sock "$out/cam.sock" --profile uvc --uvc ok --speed 2 \
            --log "$out/cam.gadget" --max-secs 400 ) > /dev/null 2>&1 &
    fi
    # the eh6 image has no /dev directory: without it open("/dev/video0") is ENOENT even with a bound camera
    ( cd "$tree" && EH_MKFS_EXTRA="/dev/" EH_QEMU_EXTRA="$qemu" DESIGNREBUILD=1 DESIGNBUILD="$out.build" \
        bash tools/design/eh6.sh "$out/guest" res=1920x1080 accel=kvm tafel=nein "mode=$mode" "uiscale=$scale" "extra=$words" lang=en \
        "drehbuch=$ROOT/tools/camapp/$script" moreprogs="camera" ) > "$out.log" 2>&1
    rm -rf "$out.build"
    [ -s "$out/guest/serial.txt" ] && grep -aq "camera: ready" "$out/guest/serial.txt"
}

verdicts() {
    python3 -I "$ROOT/tools/camapp/check.py" "$2" "$1/guest/serial.txt" > "$1.checks" 2>&1
}

report() {
    while read -r _ cname cstate cnote; do
        if [ "$cstate" = ok ]; then ok "$cname"; else bad "$cname -- $cnote"; fi
    done < "$1.checks"
}

scene() {
    local name=$1 script=$2 scale=$3 mode=$4 cam=$5 kind=$6 min=$7
    echo "== scene $name =="
    if guest "$ROOT" "$OUT/$name" "$script" "$scale" "$mode" "$cam"; then
        ok "guest run $name"
        verdicts "$OUT/$name" "$kind"
        report "$OUT/$name"
        [ "$(wc -l < "$OUT/$name.checks")" -ge "$min" ] && ok "$name: all check groups reported" || bad "$name: check groups missing"
    else
        bad "guest run $name failed"; tail -n 12 "$OUT/$name.log"
    fi
}

mutant() {
    local name=nopixels T="$OUT/mut-nopixels"
    mkdir -p "$T"
    tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$T" -xf -
    sed -i 's/make_opaque(dst, w \* h)/make_opaque(dst, 0)/' "$T/kernel/user/camera/camconv.fi"
    if cmp -s "$T/kernel/user/camera/camconv.fi" "$ROOT/kernel/user/camera/camconv.fi"; then bad "mutant $name: the sed expression changed nothing"; rm -rf "$T"; return; fi
    if guest "$T" "$OUT/m-$name" shots.txt 1 light yes; then
        ok "mutant $name booted"
        verdicts "$OUT/m-$name" shots
        local line
        line=$(grep -a "^CHECK preview_pixels " "$OUT/m-$name.checks" | head -1)
        case "$line" in *" fail "*) ok "counter-probe: preview_pixels turns red" ;; *) bad "counter-probe: preview_pixels stayed green -- ${line:-missing}" ;; esac
    else
        bad "mutant $name did not run"
    fi
    rm -rf "$T"
}

case " $PARTS " in *" live "*) scene live live.txt 1 light yes live 9 ;; esac
case " $PARTS " in *" none "*) scene none none.txt 1 light no none 3 ;; esac
case " $PARTS " in *" scales "*)
    scene scale15 shots.txt 1.5 dark yes shots 2
    scene scale2 shots.txt 2 light yes shots 2 ;;
esac
case " $PARTS " in *" mut "*) echo "== COUNTER-PROBE =="; mutant ;; esac

echo "CAMAPP: $pass passed, $fail failed"
[ "$fail" = 0 ]
