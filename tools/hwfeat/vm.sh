#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# QEMU part of the hwfeat gate: image + boot helpers. Sourced by run.sh (needs $D, ok/bad, $K = kernel image).
# One QEMU process reboots by itself (watchdog reset or `reboot`), so the CMOS store and the root image persist between
# the boots of a case; every case is its own process, i.e. starts with an empty CMOS.

PROGS="sh cat echo sleep reboot"
ACC=$([ -e /dev/kvm ] && echo kvm || echo tcg)
# Registry rows that must not take part in a case: every real feature stays off, the probe is the only candidate.
REAL_OFF="feat=psr:off,dc:off,vbl:off,xhcirpm:off"

build_programs() {
    mkdir -p "$D/bin"
    bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/progs.txt" 2>&1 && ok "programs build" || { bad "programs build"; head -5 "$D/progs.txt"; return 1; }
}

# mkimg <name> <script file> [mkfs file args...]  -> $D/<name>.img
mkimg() {
    local name=$1 script=$2; shift 2
    bash tools/mkfsfi/mkfs.sh build "$D/$name.img" 20000 /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ /var/jarvis/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) "/t/s.sh=$script" "$@" > "$D/mkfs-$name.txt" 2>&1 \
        || { bad "image $name"; tail -3 "$D/mkfs-$name.txt"; }
}

# runvm <case> <image name> <seconds> <boot words>   -> $D/<case>.klar (serial log, printable bytes only)
runvm() { {
    local name=$1 img=$2 secs=$3 words=$4
    cp "$D/$img.img" "$D/d-$name.img"
    (timeout -s KILL "$secs" qemu-system-x86_64 -accel "$ACC" -machine q35 -cpu Skylake-Client -smp 2 -m 1024 -kernel "$K" \
        -append "osum vfs $words script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none \
        -global ICH9-LPC.noreboot=false -watchdog-action reset \
        -uuid 3c1a5f10-77aa-4d52-9c3e-0a1b2c3d4e5f -smbios type=1,serial=HWFEAT-GATE \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" </dev/null >/dev/null 2>&1) 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
    mv "$D/d-$name.img" "$D/$name.disk"
    rm -f "$D/o-$name.txt"
} 2>/dev/null; }

# diskhas <case> <text>: the text is on the disk image after the run (crash reports are plain text files there)
diskhas() { grep -qa -- "$2" "$D/$1.disk"; }
has() { grep -qa -- "$2" "$D/$1.klar"; }
count() { grep -ac -- "$2" "$D/$1.klar"; }
# boots_of <case>: number of boots seen in the serial log (one "feat: store" ... no: one watchdog/boot banner each)
boots_of() { grep -ac '^firn kernel r' "$D/$1.klar"; }
# nth_block <case> <n>: the n-th /proc/features dump between ==FEAT== and ==END==
nth_block() { awk -v want="$2" '/^==FEAT==/{n++} n==want&&!/^==/{print}' "$D/$1.klar"; }
# field <case> <n> <feature> <key>: value of key=... on the feature line in dump n
field() { nth_block "$1" "$2" | awk -v f="$3" -v k="$4" '$1=="feature"&&$2==f{for(i=3;i<=NF;i++){split($i,a,"=");if(a[1]==k){print a[2];exit}}}'; }
header() { nth_block "$1" "$2" | awk -v k="$3" '$1==k{print $2;exit}'; }

# boot_feat <case> <n>: the "feat:" serial lines of the n-th boot of a case
boot_feat() { awk -v want="$2" '/^firn kernel r/{n++} n==want&&/^feat: /{print}' "$D/$1.klar"; }
# feat_boots <case>: how many boots reached /proc/features
feat_blocks() { grep -ac '^==FEAT==' "$D/$1.klar"; }
