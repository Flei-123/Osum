#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/setpersist/audio.sh -- sound.volume and sound.mute survive a reboot WITH a sound card.
#
#   bash tools/setpersist/audio.sh
#
# run.sh boots without a sound card, where settingsd keeps both keys in the plain database path.
# With a card (intel-hda) settingsd applies the value to the card first; the value must still
# reach /etc/settings.db and be re-applied to the card after the next boot. Counter-probe: a
# settingsd that skips the database write for the card path loses the values.
# Also checked: a value equal to what the card already holds (the UI sets the card first and then
# posts, so settingsd sees "unchanged") must still be written to the database.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
. tools/lib/summary.sh
summary_begin SETPERSISTAUDIO
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT
PROGS="sh cat echo sleep orientbus act settingsd"
ACCEL=tcg; [ -w /dev/kvm ] && ACCEL=kvm
VOLUME=37
# What the card holds after boot: setting it again is an "unchanged" call for settingsd.
CARD_DEFAULT=100

build_progs() { # <bindir> <treeroot>
    mkdir -p "$1"
    ( cd "$2" && bash tools/sync/build.sh "$1" 0 $PROGS ) > "$TMPD/build.txt" 2>&1
}

boot() { # <image> <script-in-image> <serial-out>
    timeout 170 qemu-system-x86_64 -accel "$ACCEL" -smp 1 -kernel "$TMPD/k0.img" -m 512 \
        -append "osum vfs audio nosounds nokbd bus script=sh $2;exit" -serial "file:$3" -display none -no-reboot \
        -drive "file=$1,format=raw,if=ide,index=0" \
        -audiodev "wav,id=snd0,path=$TMPD/o.wav,out.frequency=48000,out.channels=2,out.format=s16" \
        -device intel-hda -device hda-duplex,audiodev=snd0 \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$3" > "$3.clean" 2>/dev/null || true
}

# Boot 1 sets the card through the bus; boot 2 only starts settingsd and reads back.
write_scripts() { # <prefix>
    local head='orientbus serve 60000 &
sleep -m 300
settingsd serve 60000 &
sleep 2'
    { echo "$head"
      echo "act call settings.set key=sound.volume value=$CARD_DEFAULT"
      echo "act call settings.set key=sound.mute value=false"
      echo "echo ==DB0=="
      echo "cat /etc/settings.db"
      echo "act call settings.set key=sound.volume value=$VOLUME"
      echo "act call settings.set key=sound.mute value=true"
      echo "echo ==DB=="
      echo "cat /etc/settings.db"
      echo "echo ==END=="; } > "$1-s1.sh"
    { echo "$head"
      echo "sleep 2"
      echo "echo ==GET=="
      echo "act call settings.get key=sound.volume"
      echo "act call settings.get key=sound.mute"
      echo "echo ==END=="; } > "$1-s2.sh"
}

cycle() { # <label> <bindir>
    write_scripts "$TMPD/$1"
    bash tools/mkfsfi/mkfs.sh build "$TMPD/$1.img" 20000 /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ \
        /etc/actions.d/ /etc/orientbus/ /var/ /var/log/ \
        $(for p in $PROGS; do echo "/bin/$p=$2/$p.elf"; done) \
        "/etc/settings.schema=etc/settings.schema" \
        "/etc/actions.d/settings.actions=etc/actions.d/settings.actions" \
        "/t/s1.sh=$TMPD/$1-s1.sh" "/t/s2.sh=$TMPD/$1-s2.sh" > "$TMPD/mkfs.txt" 2>&1 \
        || { bad "mkfs failed"; tail -3 "$TMPD/mkfs.txt"; }
    boot "$TMPD/$1.img" /t/s1.sh "$TMPD/$1-1.ser"
    boot "$TMPD/$1.img" /t/s2.sh "$TMPD/$1-2.ser"
}

verdict() { # <label> -> 0 when database and card both hold the values
    local f1="$TMPD/$1-1.ser.clean" f2="$TMPD/$1-2.ser.clean" good=0
    grep -aq '==END==' "$f1" && grep -aq '==END==' "$f2" || { echo "    boot did not finish"; return 1; }
    sed -n '/==DB0==/,/==DB==/p' "$f1" | grep -aq "^sound.volume=$CARD_DEFAULT" || { echo "    boot 1: unchanged sound.volume=$CARD_DEFAULT not stored"; good=1; }
    sed -n '/==DB0==/,/==DB==/p' "$f1" | grep -aq '^sound.mute=false' || { echo "    boot 1: unchanged sound.mute=false not stored"; good=1; }
    grep -aq "^sound.volume=$VOLUME" "$f1" || { echo "    boot 1: no sound.volume=$VOLUME in /etc/settings.db"; good=1; }
    grep -aq '^sound.mute=true' "$f1" || { echo "    boot 1: no sound.mute=true in /etc/settings.db"; good=1; }
    grep -aq "value=$VOLUME" "$f2" || { echo "    boot 2: card volume is not $VOLUME"; good=1; }
    grep -aq 'value=true' "$f2" || { echo "    boot 2: card is not muted"; good=1; }
    return $good
}

echo "== 1. build =="
. tools/lib/firnenv.sh
if build_progs "$TMPD/bin" "$(pwd)"; then ok "programs build ($PROGS)"; else bad "programs do not build"; tail -5 "$TMPD/build.txt"; fi
if bash tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1; then ok "kernel builds"; else bad "kernel does not build"; tail -5 "$TMPD/k.txt"; fi

echo "== 2. volume and mute survive a reboot with a sound card =="
cycle main "$TMPD/bin"
if verdict main; then ok "database holds both values, card restored to volume $VOLUME and muted"; else bad "sound state lost across the reboot"; fi

echo "== 3. counter-probe: no database write on the card path =="
M="$TMPD/mut"; mkdir -p "$M"
tar -C "$(pwd)" --exclude=.git -cf - . | tar -C "$M" -xf -
sed -i 's/return !ulib.bad(r) \&\& stored_put(i, v)/return !ulib.bad(r)/' "$M/kernel/user/settingsd.fi"
if cmp -s "$M/kernel/user/settingsd.fi" kernel/user/settingsd.fi; then bad "mutant changed nothing"; else
    if build_progs "$TMPD/mbin" "$M"; then
        cycle mut "$TMPD/mbin"
        if verdict mut > /dev/null; then bad "mutant keeps the sound state"; else ok "mutant loses the sound state: the gate goes red"; fi
    else bad "mutant does not build"; fi
fi
rm -rf "$M"

echo "== 4. counter-probe: unchanged calls do not reach the database =="
M="$TMPD/mut2"; mkdir -p "$M"
tar -C "$(pwd)" --exclude=.git -cf - . | tar -C "$M" -xf -
sed -i '/let _kept: bool = stored_put(i, v)/d' "$M/kernel/user/settingsd.fi"
if cmp -s "$M/kernel/user/settingsd.fi" kernel/user/settingsd.fi; then bad "mutant 2 changed nothing"; else
    if build_progs "$TMPD/m2bin" "$M"; then
        cycle mut2 "$TMPD/m2bin"
        if verdict mut2 > /dev/null; then bad "mutant 2 stores unchanged values"; else ok "mutant 2 drops unchanged values: the gate goes red"; fi
    else bad "mutant 2 does not build"; fi
fi
rm -rf "$M"
summary_emit "$pass" "$fail" 5
