#!/usr/bin/env bash
ROOT_START=4096
ESP_START=2048
ESP_SECTORS=2048
GPT_ARRAY_SECTORS=32

blank_image() {
    rm -f "$1"
    dd if=/dev/null of="$1" bs=512 seek="$2" count=0 status=none
}

part_image() {
    local label=$1 out=$2
    local fs=$TMPD/fsonly.img
    bash tools/mkfsfi/mkfs.sh build "$fs" "$BASE_BLOCKS" --v3 --inodes=256 --time=1780000000 --karten=$BASE_MAPS $SPEC "/hello.txt=$TMPD/hello.txt" >"$TMPD/mkp.txt" 2>&1 || return 1
    local tail_sectors=0 esp_type=c root_type=83
    if [ "$label" = gpt ]; then
        tail_sectors=$((GPT_ARRAY_SECTORS + 1))
        esp_type=U
        root_type=L
    fi
    blank_image "$out" $((ROOT_START + BASE_BLOCKS + tail_sectors))
    printf 'label: %s\nstart=%s,size=%s,type=%s\nstart=%s,size=%s,type=%s\n' "$label" \
        "$ESP_START" "$ESP_SECTORS" "$esp_type" "$ROOT_START" "$BASE_BLOCKS" "$root_type" | sfdisk -q "$out" >/dev/null 2>&1 || return 1
    dd if="$fs" of="$out" bs=512 seek=$ROOT_START conv=notrunc status=none || return 1
    extend_to "$out" "$DEV_MIB"
}

root_sectors() {
    sfdisk -d "$1" 2>/dev/null | sed -n 's/.*start= *'"$ROOT_START"', *size= *\([0-9]*\).*/\1/p' | head -1
}

fs_view() {
    local img=$1 sectors=$2 out=$3
    dd if="$img" of="$out" bs=512 skip=$ROOT_START count="$sectors" status=none
}

bigdisk_case() {
    local label=$1 tail_sectors=0
    [ "$label" = gpt ] && tail_sectors=$((GPT_ARRAY_SECTORS + 1))
    local total=$((DEV_MIB * 2048))
    local want=$((total - tail_sectors - ROOT_START))
    echo "== 7. $label disk larger than the image =="
    part_image "$label" "$TMPD/$label.img" && ok "$label image: root partition $BASE_BLOCKS sectors on a ${DEV_MIB} MiB disk" || { bad "$label image build"; return; }
    num "$label: partition before" "$(root_sectors "$TMPD/$label.img")" eq "$BASE_BLOCKS"
    cp --sparse=always "$TMPD/$label.img" "$TMPD/$label.live.img"
    run_guest "$K" "$TMPD/$label.live.img" "script=ota system grow status;ota system grow;ota system grow status;df;cat /hello.txt;growfill big /after.bin 8;growfill bigcheck /after.bin 8;fsck /dev/hda;exit" "$TMPD/$label.g.txt"
    clean "$TMPD/$label.g.txt" | grep -a "grow:\|fsck: errors\|hello grow\|growfill:" | head -20 | sed 's/^/        /'
    num "$label: guest state before (0 = no room: device equals file system)" "$(clean "$TMPD/$label.g.txt" | grep -a '^grow: state ' | head -1 | sed 's/.* //')" eq 0
    grep -aq "^grow: partition extended to $want sectors" "$TMPD/$label.g.txt" && ok "$label: guest extended the partition to $want sectors" || bad "$label: no 'partition extended to $want sectors'"
    grep -aq '^grow: done' "$TMPD/$label.g.txt" && ok "$label: file system grow reported done" || bad "$label: file system grow did not run"
    num "$label: fs blocks after grow" "$(gval "$TMPD/$label.g.txt" 'fs blocks')" eq "$want"
    num "$label: guest fsck errors" "$(val "$TMPD/$label.g.txt" fsck errors)" eq 0
    num "$label: bad chunks in the new area" "$(badsum "$TMPD/$label.g.txt")" eq 0
    grep -aq 'hello grow' "$TMPD/$label.g.txt" && ok "$label: old file readable" || bad "$label: old file unreadable"
    num "$label: host: root partition sectors after boot" "$(root_sectors "$TMPD/$label.live.img")" eq "$want"
    fs_view "$TMPD/$label.live.img" "$want" "$TMPD/$label.fs.img"
    num "$label: host: fs blocks" "$(lval "$TMPD/$label.fs.img" blocks)" eq "$want"
    python3 tools/fsrobust/check.py struktur "$TMPD/$label.fs.img" >"$TMPD/$label.h.txt" 2>&1 && ok "$label: host check.py struktur" || bad "$label: host check.py struktur"
    if [ "$label" = gpt ]; then
        sgdisk -v "$TMPD/$label.live.img" 2>&1 | grep -q "No problems found" && ok "gpt: sgdisk finds no problems (backup at the new end)" || bad "gpt: sgdisk reports problems"
    fi
    run_guest "$K" "$TMPD/$label.live.img" "script=ota system grow;ota system grow status;exit" "$TMPD/$label.g2.txt"
    grep -aq 'partition extended' "$TMPD/$label.g2.txt" && bad "$label: second boot extends again" || ok "$label: second run leaves the partition alone"
    if [ -f "$TMPD/old/k.mb" ]; then
        cp --sparse=always "$TMPD/$label.img" "$TMPD/$label.old.img"
        run_guest "$TMPD/old/k.mb" "$TMPD/$label.old.img" "script=ota system grow;exit" "$TMPD/$label.o.txt"
        grep -aq '^grow: not possible' "$TMPD/$label.o.txt" && ok "$label: COUNTER-PROBE old kernel: 'grow: not possible'" || bad "$label: counter-probe old kernel did not fail"
        num "$label: counter-probe partition unchanged" "$(root_sectors "$TMPD/$label.old.img")" eq "$BASE_BLOCKS"
    fi
}
