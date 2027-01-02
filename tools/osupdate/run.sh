#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/osupdate/run.sh -- SELFUPDATE stage 1 gate (docs/SELFUPDATE.md).
#
# `ota system search|apply|confirm` on a REAL installed disk (GPT + FAT32 ESP, OVMF + osboot, QEMU),
# against a local HTTPS feed (tools/ota/server.py serving system/dev, signed with the test key the
# test image trusts). The "new" kernel is the built kernel with a patched commit string, so the
# running version is observable (`osum <hash>` on the first serial line, /proc/version).
#
#   bash tools/osupdate/run.sh [--keep]
#
# SECTIONS
#   1. build + install, user file written, feeds (good / bad-hash / bad-sig / not newer) published
#   2. good update: apply restart -> slot B on the ESP, trial boot runs the NEW kernel, confirm
#      promotes B -> A, SYSVERSION grows, next boot (slot A) still runs it, user file survived
#   3. negative: bad signature -> nothing touched on the ESP
#   4. negative: bad kernel hash -> download refused, no slot B, config untouched
#   5. negative: trial kernel dies right after ab_boot (`abpanic` word on entry B only) ->
#      3 attempts, loader back on slot A, old kernel runs, update dropped, user file survived
#   6. counter-proof: an update that is not newer is refused
#   7. periodic check of the service (installs nothing)
#   8. stage 2 raw: /bin overlay without gzip (fallback transport), old files moved to /system/old
#   9. stage 2 negative: overlay file with a wrong hash in a signed list -> refused, /bin untouched
#  10. stage 2 negative: gz with a flipped bit but a matching transport hash -> gunzip CRC refuses
#  11. stage 2 power cut: journal + half-moved files without a pending note -> restored on next confirm
#  12. UPD-3/UPD-2 live apply: the offered kernel is byte-identical to slot A -> `ota system apply` swaps the
#      overlay in WITHOUT a trial, restart or slot B; version grows at once, a running `launcher` is ended
#      (shell supervisor restarts it), old backups gone; counter-proof: section 2 (other kernel = slot B)
#  13. trust-root delivery (sysfile roots): rootsctl apply from the signed list; counter-proofs wrong hash, junk block
#  23. boot partition space: slot B too big -> "boot partition full: X MB free, Y MB needed", stale gz cleared, update fits
#  24. write lock: root on RAM (live/stick style, boot word sata), ESP disk locked by wlock -> apply unlocks only the ESP disk and locks it again; counter-proof: a plain write is denied
#  25. large overlay: 380 files + 20 links (journal far above the old 8 KiB cap), live apply succeeds, apply log readable at /var/log/ota-apply.log; counter-proof: log names the failing file when a target is blocked
#  26. non-root apply: `ota system apply`/`fetch` as an ordinary user is refused up front with the root-rights message (no error 13 deep in the kernel write); counter-proof: root apply stages slot B (section 24)
#  14. absolute overlay targets (/etc, /usr/share), syslink of /apps/<x>.osp/start to a new /bin file, reboot, counter-proofs
#  15. detached apply (apply bg): running/done/failed state + log, second call refused, stale state released, force,
#      a mark left by a power cut is dropped at the next boot
#  19. single system apps (sysapp lines, tools/ota/publish_app.py): delta, no kernel, ABI gate, self-check rollback, signature/hash counter-proofs
#  21. loader switch: ota system loader osboot|status over the EFI/BOOT, EFI/xoffi, EFI/orientos paths, honest status, apply refused without osboot files
#  22. update UX: `ota system fetch` pre-downloads (phase downloaded, size/done in sys.stand), apply uses the cache, `ota system restart` reboots into the trial; service pre-download; broken pre-downloaded kernel rolls back
#  27. system trial guard: (a) HP flow, `ota boot` promotes a healthy trial without `ota confirm`;
#      (b) a trial kernel nobody confirms (no desktop, so no `ota boot`) restarts by itself and is
#      back on the old kernel after the trial limit; (c) a confirmed trial is left alone;
#      (d) the dropped update applied again stages, boots as a trial and promotes.
#      Counter-proof: old tree without the guard stays up on the unconfirmed trial kernel.
#  28. restart that never tried the trial (dual-boot menu, other loader path): osboot has counted no try,
#      the config still says `default 2` -> the update stays pending (not dropped) and the next boot
#      that does try slot B runs the new kernel. Counter-proof: the loader counted a try (osboot.try 1)
#      and the old kernel runs anyway -> the update is dropped as before, the apply-log tail in
#      `ota system status` ends with that verdict and `ota system restart` says nothing is pending. The not-tried boot also
#      replaces a stale ESP loader with the shipped one (apply ran in an older ota), so the next restart tries.
#  29. A system update never writes over a Store package but renews the image copy (docs/APP-STORE-SPLIT.md):
#      calc = superseded bundle (parked copy renewed). A device with a Store package of
#      settings (rev N+1) and an image bundle of explorer gets a system update whose image carries older/other
#      bundle files for both; the kernel is exchanged and confirmed, the Store app files stay byte-identical, an app
#      without a bundle (viewer) is laid by the update as the fallback. Counter-proof: the same section is red on the
#      tree before the fix (OTA overwrote INFO/start of an active package).
#  30. module key rotation (r109, sec_keyrotate.sh): a device whose kernel trusts only the old keys takes a real
#      update to the release kernel plus re-signed driver packages; afterwards only the new key is accepted
#  31. driver packages travel with the stand (drivers.part.sh): only installed ones are renewed
#  17. split overlay file (--split-gz): parts as ordinary overlay files, cut line refused, joined by sha256, link, wrong join hash refused
# Sections 2 and 5 run with the gzip feed (kernel + overlay files as .gz, streaming gunzip on the
# device): the trial boot sees the new /bin files, confirm drops the backups, a lost trial restores them.
# OSU_SECS="8 9" runs only the listed sections (1 always runs); OSU_ONLY7=1 = "7".
#   7. periodic system check of the service (`ota service 1 system`): finds, fetches the changelog,
#      marks the notification, installs nothing; a not-newer feed stays `current`
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
KEEP=${1:-}
OWN_OUT=0
if [ -z "${OUT:-}" ]; then OUT=$(mktemp -d "${TMPDIR:-/tmp}/osupdate-run.XXXXXX"); OWN_OUT=1; fi
mkdir -p "$OUT"
. "$ROOT/tools/lib/lock.sh" && osum_sperre "$OUT"
export OUT
. "$ROOT/tools/lib/firnenv.sh"
. "$ROOT/tools/bootloader/lib.sh"
PORT=${OSU_PORT:-$(( 18000 + ($$ % 900) ))}
NETZ="nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0"
export OSUM_CPU=${OSUM_CPU:-SandyBridge}   # no AVX2 for /bin/fetch (docs/OTA.md)
export OTA_DRIVE=${OTA_DRIVE:-ahci}      # installed disk on AHCI (DMA): ESP file copies of 8.6 MB take 30 s instead of >10 min over IDE PIO
# the test packages are signed with the development key, which a product (release) kernel refuses
export OSUM_KEY_PROFILE=test

pass=0
fail=0
if [ -n "${OSU_ONLY7:-}" ] && [ -z "${OSU_SECS:-}" ]; then OSU_SECS="7"; fi
want() { [ -z "${OSU_SECS:-}" ] && return 0; case " $OSU_SECS " in *" $1 "*) return 0 ;; esac; return 1; }
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
gleich() { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$2', expected '$3'"; fi; }
hat() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
line_has() { tr -d '\r' < "$1" | grep -qxF -- "$2" && ok "$3" || bad "$3 -- line '$2' missing"; }
line_hasnot() { tr -d '\r' < "$1" | grep -qxF -- "$2" && bad "$3 -- line '$2' present but must not be" || ok "$3"; }
hatnicht() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' present but must not be" || ok "$3"; }

SRVPID=""
dienst_aus() {
    if [ -n "$SRVPID" ]; then kill "$SRVPID" 2>/dev/null; wait "$SRVPID" 2>/dev/null; fi
    SRVPID=""
}
dienst() { # <root>
    dienst_aus
    : > "$OUT/srv.log"
    python3 tools/ota/server.py --wurzel "$1" --port "$PORT" \
        --cert "$OUT/certs/srv.pem" --key "$OUT/certs/srv.key" ${SRV_EXTRA:-} \
        --log "$OUT/srv.log" > "$OUT/srv.out" 2>&1 &
    SRVPID=$!
    local i
    for i in $(seq 1 40); do
        grep -qa "^START port=$PORT " "$OUT/srv.log" 2>/dev/null && return 0
        sleep 0.2
    done
    return 1
}
aufraeumen() {
    dienst_aus
    if [ "$OWN_OUT" = 1 ] && [ "$KEEP" != "--keep" ] && [ -z "${OSU_KEEP:-}" ]; then rm -rf "$OUT"; fi
}
trap aufraeumen EXIT

ESP="$OUT/ziel.img@@1048576"
esp_get() { mcopy -i "$ESP" "::/$1" - 2>/dev/null; }
esp_put() { mcopy -o -i "$ESP" "$1" "::/$2"; }
esp_sha() { esp_get "$1" | sha256sum | cut -d' ' -f1; }
esp_has() { mdir -i "$ESP" "::/$1" > /dev/null 2>&1; }
esp_free() { mdir -i "$ESP" :: 2>/dev/null | sed -n 's/^ *\([0-9 ]*\) bytes free.*/\1/p' | tr -d ' '; }
conf_default() { esp_get osboot.cfg | sed -n 's/^default *//p'; }
commit_of() { first_line "$1" | sed 's/^osum //' | cut -c1-7; }

# One boot of the installed disk. The first boot of a case lets oneshot.sh write the (one entry)
# config; later boots keep the ESP config and only swap the script= of every entry.
lauf() { # name script [keep]
    local n=$1 sk=$2
    if [ "${3:-}" = keep ]; then
        esp_get osboot.cfg > "$OUT/$n.conf0"
        python3 - "$OUT/$n.conf0" "$OUT/$n.conf" "$sk" <<'EOF'
import re, sys
t = open(sys.argv[1], encoding="latin1").read()
t = re.sub(r"script=.*", lambda m: "script=" + sys.argv[3], t)
open(sys.argv[2], "w", encoding="latin1").write(t)
EOF
        esp_put "$OUT/$n.conf" osboot.cfg
        ESP_KEEP=1 OTA_NETZ="$NETZ" OUT="$OUT" bash tools/install/oneshot.sh "$n" platte "$sk" 600 > /dev/null 2>&1
    else
        OTA_NETZ="$NETZ" OUT="$OUT" bash tools/install/oneshot.sh "$n" platte "$sk" 600 > /dev/null 2>&1
    fi
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/$n.txt" 2>/dev/null
    cat "$OUT/$n.rc" 2>/dev/null
}
first_line() { grep -a -m1 '^osum ' "$1" | tr -d '\r'; }
fresh_disk() { cp --sparse=always "$OUT/basis.img" "$OUT/ziel.img"; }

echo "== 1. build + install + feeds =="
[ -x "$FIRNC" ]  && ok "pinned compiler" || bad "pinned compiler missing"
bash tools/install/pakete.sh "$OUT" > "$OUT/pak.log" 2>&1 && ok "base packages + test key (tools/install/pakete.sh)" || { tail -5 "$OUT/pak.log"; bad "install/pakete.sh"; }
python3 tools/ota/mkcerts.py "$OUT/certs" ota.test 10.0.2.2 > "$OUT/certs.log" 2>&1 && ok "certificates" || { cat "$OUT/certs.log"; bad "mkcerts.py"; }
cat > "$OUT/ota.conf" <<EOF
source=https://10.0.2.2:$PORT
name=ota.test
channel=dev
abstand=3600
auto=nein
frist=15
EOF
printf '00000100\n' > "$OUT/sysver"
printf 'GateOS build 100 (aaaaaaa) 2026-01-01T00:00Z\n' > "$OUT/osver"
# /bin overlay fixtures: OLD files go into the image, the NEW set is published in the feed
mkdir -p "$OUT/ovl" "$OUT/ovl-old"
python3 - "$OUT" <<'EOF'
import os, random, sys
o = sys.argv[1]
words = ["alpha", "beta", "gamma", "delta", "kernel", "system", "update", "overlay", "taskbar", "login"]
def text(n, seed):
    r = random.Random(seed)
    return "".join("line %d %s %s %08x\n" % (i, r.choice(words), r.choice(words), r.getrandbits(32))
                   for i in range(n))
def put(path, data):
    open(path, "wb").write(data if isinstance(data, bytes) else data.encode())
put(o + "/ovl/gate-ovl.txt", "OVERLAY-NEW-CONTENT\n")
put(o + "/ovl/gate-new.txt", "BRAND-NEW-FILE\n")
put(o + "/ovl/gate-big.txt", text(8000, 1))                      # ~270 KB: many 32 KiB windows, long matches
put(o + "/ovl/gate-rnd.bin", random.Random(3).randbytes(40000))  # incompressible: stored blocks
put(o + "/ovl-old/gate-ovl.txt", "OVERLAY-OLD-CONTENT\n")
put(o + "/ovl-old/gate-big.txt", text(300, 2))
put(o + "/ovl-old/gate-rnd.bin", random.Random(4).randbytes(900))
EOF
h() { sha256sum "$1" | cut -d' ' -f1; }
H_BIG_NEW=$(h "$OUT/ovl/gate-big.txt"); H_RND_NEW=$(h "$OUT/ovl/gate-rnd.bin")
H_BIG_OLD=$(h "$OUT/ovl-old/gate-big.txt"); H_RND_OLD=$(h "$OUT/ovl-old/gate-rnd.bin")
PROGS_DEF=$(sed -n 's/^PROGS=${PROGS:-"\(.*\)"}$/\1/p' tools/install/build.sh)
[ -n "$PROGS_DEF" ] && export PROGS="$PROGS_DEF shasum" || bad "cannot read the default PROGS of install/build.sh"
SEED="user-data-$$-$(date +%s)"
printf '%s\n' "$SEED" > "$OUT/gate-seed"
bash tools/bootloader/build.sh "$OUT/osboot-base.efi" > "$OUT/osboot-base.log" 2>&1 || bad "osboot build"
{ cat "$OUT/osboot-base.efi"; head -c 4096 /dev/zero; } > "$OUT/osboot-stand-in.efi"
printf 'timeout 0\n' > "$OUT/osboot-stand-in.cfg"
printf 'logo\n' > "$OUT/osboot-stand-in.logo"
# driver packages: version 1 installed in the image, version 2 (plus one the device lacks) in the stand.
# olddemo is never delivered again (section 30: the package a key rotation leaves dead).
bash tools/module/build.sh "$OUT/edudemo.omod" --source module/store/edudemo.fi > "$OUT/edudemo.log" 2>&1 || bad "edudemo module"
mkdrv() { python3 tools/drvstore/mkpkg.py build "$1" --name "$2" --version "$3" --module "$OUT/edudemo.omod" --match "${4:-pci 1234:11e8}" --rights mmio > /dev/null; }
mkdrv "$OUT/drv-old" edudemo 1
mkdrv "$OUT/drv-old" olddemo 1 "pci 1234:0001"
mkdrv "$OUT/drv-new" edudemo 2
mkdrv "$OUT/drv-new" otherpkg 2
DRV_FILES="/lib/ /lib/drivers/"
for d in "$OUT"/drv-old/*; do
    DRV_FILES="$DRV_FILES /lib/drivers/$(basename "$d")/"
    for f in "$d"/*; do DRV_FILES="$DRV_FILES /lib/drivers/$(basename "$d")/$(basename "$f")=$f"; done
done
OTA_ROOTS="$OUT/certs/ca.pem" OTA_CONF="$OUT/ota.conf" ZIEL_MIB=96 \
    EXTRA="/usr/ /usr/share/ /usr/share/osboot/ /usr/share/osboot/osboot.efi=$OUT/osboot-stand-in.efi /usr/share/osboot/osboot.cfg=$OUT/osboot-stand-in.cfg /usr/share/osboot/osboot.logo=$OUT/osboot-stand-in.logo /system/SYSVERSION=$OUT/sysver /etc/osversion=$OUT/osver /gate-seed=$OUT/gate-seed /bin/gate-ovl.txt=$OUT/ovl-old/gate-ovl.txt /bin/gate-big.txt=$OUT/ovl-old/gate-big.txt /bin/gate-rnd.bin=$OUT/ovl-old/gate-rnd.bin $DRV_FILES" \
    bash tools/install/build.sh "$OUT" > "$OUT/build.log" 2>&1 \
    && ok "image built (kernel $(stat -c%s "$OUT/k.mb") octets)" || { tail -20 "$OUT/build.log"; bad "install/build.sh"; }
INSTALL_DEV=hda; [ "$OTA_DRIVE" = ahci ] && INSTALL_DEV=sda
rm -f "$OUT/ziel.img"
head -c $((96 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
OUT="$OUT" bash tools/install/oneshot.sh inst iso "install /dev/$INSTALL_DEV --yes;exit" 900 > /dev/null 2>&1
gleich "install onto an empty GPT disk" "$(cat "$OUT/inst.rc" 2>/dev/null)" "21"
mdir -i "$ESP" ::/ > /dev/null 2>&1 && ok "ESP (partition 1) is a readable FAT" || bad "ESP unreadable"

# baseline boot: write the user file (runtime write onto the persistent root)
rc=$(lauf base0 "cp /gate-seed /users/gate.txt;cat /users/gate.txt;cat /system/SYSVERSION;ota system status;exit")
gleich "baseline boot" "$rc" "21"
OLD=$(commit_of "$OUT/base0.txt")
[ -n "$OLD" ] && ok "old kernel commit $OLD" || bad "no 'osum <hash>' line on the baseline boot"
hat "$OUT/base0.txt" "$SEED" "user file written + read back on the root partition"
hat "$OUT/base0.txt" "00000100" "SYSVERSION of the image is 00000100"
hat "$OUT/base0.txt" "system: no update pending" "no update pending"
cp --sparse=always "$OUT/ziel.img" "$OUT/basis.img"
OLDSHA=$(esp_sha osum.mb)

# the "new" kernel: same binary, other commit string (so the running version is observable)
NEW=$(printf '%s' "$OLD-new" | sha256sum | cut -c1-7)
mkdir -p "$OUT/img-new" "$OUT/img-old"
bash tools/kernel/recommit.sh "$OUT/k.mb.elf" "$NEW" "$OUT/img-new/osum.mb" > /dev/null \
    && ok "new kernel prepared (commit $NEW)" || bad "patching the kernel failed"
cp "$OUT/k.mb" "$OUT/img-old/osum.mb"
KSHA=$(sha256sum "$OUT/img-new/osum.mb" | cut -d' ' -f1)
MODULE_KEYS=tools/module/keys.test
pubt() { # <imgdir> <feed> <channel> [args] -- signed with the test key the image trusts
    local i=$1 f=$2 c=$3; shift 3
    python3 tools/ota/publish_system.py "$i" "$f" "$c" --key "$OUT/geheim.key" \
        --module-keys "$MODULE_KEYS" "$@" > "$OUT/pub.log" 2>&1
}
printf 'Gate build: new kernel, patched commit %s\n' "$NEW" > "$OUT/notes.txt"
# the running /bin/ota itself is part of the overlay (byte-identical copy): rename of a running program
cp "$OUT/bin/ota" "$OUT/ovl/ota" && H_OTA=$(h "$OUT/ovl/ota") || bad "no built ota to put into the overlay"
# free-space fixture: claims 200 MB (zeros, gz is tiny) on a 96 MiB disk
mkdir -p "$OUT/ovl-big"; head -c $((200 * 1024 * 1024)) /dev/zero > "$OUT/ovl-big/gate-huge.bin"
pubt "$OUT/img-new" "$OUT/feed-good" dev --count 200 --notes "$OUT/notes.txt" --overlay "$OUT/ovl" --gz && ok "good feed: build 200 (gzip + 5 overlay files)" || { cat "$OUT/pub.log"; bad "publish good"; }
pubt "$OUT/img-new" "$OUT/feed-raw" dev --count 200 --notes "$OUT/notes.txt" --overlay "$OUT/ovl" && ok "raw feed: build 200 (no gzip, 5 overlay files)" || { cat "$OUT/pub.log"; bad "publish raw"; }
pubt "$OUT/img-new" "$OUT/feed-huge" dev --count 200 --overlay "$OUT/ovl-big" --gz && ok "huge overlay feed (200 MB claimed)" || { cat "$OUT/pub.log"; bad "publish huge"; }
pubt "$OUT/img-new" "$OUT/feed-badovl" dev --count 200 --overlay "$OUT/ovl" --gz --bad-ovl-hash && ok "bad overlay hash feed" || bad "publish bad-ovl-hash"
pubt "$OUT/img-new" "$OUT/feed-badgz" dev --count 200 --overlay "$OUT/ovl" --gz --bad-gz && ok "bad gz feed (flipped bit inside the deflate data)" || bad "publish bad-gz"
grep -qa "^sysgz" "$OUT/feed-good/system/dev/VERZEICHNIS" && grep -qa "^sysfile.file" "$OUT/feed-good/system/dev/VERZEICHNIS" && ok "list carries sysfile file + sysgz lines" || bad "list lacks the overlay lines"
pubt "$OUT/img-new" "$OUT/feed-badsig" dev --count 200 --bad-sig && ok "bad-signature feed" || bad "publish bad-sig"
pubt "$OUT/img-new" "$OUT/feed-badhash" dev --count 200 --bad-hash && ok "bad-hash feed" || bad "publish bad-hash"
pubt "$OUT/img-new" "$OUT/feed-old" dev --count 100 && ok "not-newer feed (build 100)" || bad "publish old"

echo
if want 2; then
echo "== 2. good update: apply restart -> trial of B -> confirm -> promoted =="
fresh_disk
dienst "$OUT/feed-good" && ok "feed up on 127.0.0.1:$PORT" || bad "feed does not start"
# An app update that waits for its trial must not hold the system update up; a failed trial goes back before both.
rc=$(lauf g1 "echo gen=00000000 vor=00000006 v=00 ok=0 > /system/TRIAL;ota system search;ota system apply restart;ota system status;exit")
hat "$OUT/g1.txt" "system: update available" "search sees the update"
hat "$OUT/g1.txt" "system: available build 200" "available build 200"
hat "$OUT/g1.txt" "Gate build: new kernel" "changelog is shown"
hat "$OUT/g1.txt" "system: staged in slot B" "apply stages slot B"
hat "$OUT/g1.txt" "system: restarting" "apply restart restarts"
hatnicht "$OUT/g1.txt" "system: no update pending" "the script after the restart line did not run (machine went down)"
esp_has osum-b.mb && ok "ESP now holds osum-b.mb" || bad "no osum-b.mb on the ESP"
gleich "slot B hash == signed hash" "$(esp_sha osum-b.mb)" "$KSHA"
gleich "slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
gleich "boot default is 2" "$(conf_default)" "2"
esp_get osboot.cfg | grep -qa 'osum-b.mb' && ok "entry B points at osum-b.mb" || bad "no entry B"
mdir -i "$ESP" ::/ > /dev/null 2>&1 && ok "ESP FAT still readable" || bad "ESP FAT damaged"
rc=$(lauf g2 "cat /system/SYSVERSION;ota system status;cat /bin/gate-ovl.txt;shasum /bin/gate-big.txt /bin/gate-rnd.bin /bin/ota;exit" keep)
hat "$OUT/g2.txt" "$H_OTA" "trial boot: the replaced /bin/ota is byte-identical"
hat "$OUT/g2.txt" "OVERLAY-NEW-CONTENT" "trial boot: new /bin file (gz transport)"
hat "$OUT/g2.txt" "$H_BIG_NEW" "trial boot: gunzipped 270 KB file is byte-identical"
hat "$OUT/g2.txt" "$H_RND_NEW" "trial boot: gunzipped incompressible file is byte-identical"
gleich "trial boot ran" "$rc" "21"
gleich "the NEW kernel runs (first serial line)" "$(commit_of "$OUT/g2.txt")" "$NEW"
hat "$OUT/g2.txt" "ab: gen=" "ab_boot counted the trial"
hat "$OUT/g2.txt" "system: pending trial of build" "status shows the pending trial"
gleich "slot A still untouched before confirm" "$(esp_sha osum.mb)" "$OLDSHA"
gzip -9 -n -c "$OUT/img-old/osum.mb" > "$OUT/stale.gz"
esp_put "$OUT/stale.gz" osum.mb.gz
esp_has osum.mb.gz && ok "precondition: stale osum.mb.gz planted next to slot A before confirm" || bad "could not plant the stale osum.mb.gz"
head -c 98304 "$OUT/img-old/osum.mb" > "$OUT/partial.nw"
esp_put "$OUT/partial.nw" osum.nw
esp_has osum.nw && ok "precondition: partial osum.nw (interrupted copy) planted next to slot A" || bad "could not plant the partial osum.nw"
LDR_BEFORE=$(esp_sha EFI/BOOT/BOOTX64.EFI)
rc=$(lauf g3 "ota system confirm;ota system status;cat /system/SYSVERSION;cat /etc/osversion;ls /system/old;ls /system;cat /system/TRIAL;exit" keep)
hat "$OUT/g3.txt" "system: overlay committed" "confirm commits the overlay"
hatnicht "$OUT/g3.txt" "SYSOVL" "journal removed"
hat "$OUT/g3.txt" "vor=00000006 v=02 ok=1" "the shared trial kept the generation the waiting app update goes back to"
# only the output of `ls /system/old` counts (the boot log lists /bin and shows gate-ovl.txt)
sed -n '/^osum\$ ls \/system\/old/,/^osum\$ ls -> /p' "$OUT/g3.txt" > "$OUT/g3.old"
[ -s "$OUT/g3.old" ] && ok "ls /system/old output captured" || bad "ls /system/old output missing"
hatnicht "$OUT/g3.old" "gate-ovl.txt" "backups removed from /system/old"
hatnicht "$OUT/g3.old" "ota" "no ota backup left in /system/old"
hat "$OUT/g3.txt" "system: new kernel confirmed and promoted to slot A" "confirm promotes B -> A"
gleich "slot A == new kernel" "$(esp_sha osum.mb)" "$KSHA"
esp_has osum.mb.gz && bad "stale osum.mb.gz survived the kernel copy (kpublish.drop_gz)" || ok "stale osum.mb.gz removed by the kernel copy to slot A"
esp_has osum.nw && bad "staging file osum.nw left behind after the promotion" || ok "slot A was replaced atomically (no staging file left, partial one overwritten)"
gleich "boot default back to 1" "$(conf_default)" "1"
hat "$OUT/g3.txt" "00000200" "SYSVERSION is 200 (00000200)"
hat "$OUT/g3.txt" "GateOS build 200 ($NEW)" "promotion rewrites /etc/osversion (product kept, build + commit new)"
hat "$OUT/g3.txt" "system: no update pending" "nothing pending any more"
hat "$OUT/g3.txt" "loader: new osboot staged, the next restart tries it" "promotion stages the shipped loader for probation"
gleich "installed loader untouched by the update" "$(esp_sha EFI/BOOT/BOOTX64.EFI)" "$LDR_BEFORE"
rc=$(lauf g4 "cat /users/gate.txt;ota system search;ota confirm;exit" keep)
hat "$OUT/g4.txt" "osboot: trying new loader 1" "next restart goes through the candidate"
hat "$OUT/g4.txt" "loader: osboot updated" "confirmed boot takes the new loader over"
gleich "the ESP loader is now the shipped one" "$(esp_sha EFI/BOOT/BOOTX64.EFI)" "$(sha256sum "$OUT/osboot-stand-in.efi" | cut -d' ' -f1)"
gleich "next boot (slot A)" "$(commit_of "$OUT/g4.txt")" "$NEW"
hat "$OUT/g4.txt" "$SEED" "user file survived the update"
hat "$OUT/g4.txt" "system: up to date" "search now says up to date"
dienst_aus

echo
fi
if want 3; then
echo "== 3. negative: bad signature =="
fresh_disk
dienst "$OUT/feed-badsig" || bad "feed does not start"
rc=$(lauf s1 "ota system search;ota system apply;ota system status;exit")
hatnicht "$OUT/s1.txt" "system: staged" "nothing staged"
hatnicht "$OUT/s1.txt" "system: update available" "no update announced from a forged list"
esp_has osum-b.mb && bad "osum-b.mb exists" || ok "no slot B on the ESP"
gleich "slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
gleich "boot default unchanged (no line)" "$(conf_default)" ""
hat "$OUT/s1.txt" "system: no update pending" "no pending record"
dienst_aus

echo
fi
if want 4; then
echo "== 4. negative: bad kernel hash in a correctly signed list =="
fresh_disk
dienst "$OUT/feed-badhash" || bad "feed does not start"
rc=$(lauf h1 "ota system apply;ota system status;exit")
hat "$OUT/h1.txt" "ota: kernel download or check failed" "hash mismatch refused"
hatnicht "$OUT/h1.txt" "system: staged" "nothing staged"
esp_has osum-b.mb && bad "bad file left on the ESP" || ok "the bad download was removed"
gleich "slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
gleich "boot default unchanged (no line)" "$(conf_default)" ""
hat "$OUT/h1.txt" "system: no update pending" "no pending record"
dienst_aus

echo
fi
if want 5; then
echo "== 5. negative: trial kernel dies right after ab_boot -> back on slot A =="
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf p1 "cp /gate-seed /users/gate2.txt;ota system apply;exit")
hat "$OUT/p1.txt" "system: staged in slot B" "staged"
dienst_aus
# the fault is injected into entry B ONLY (kernel word abpanic), the way a broken kernel would be
esp_get osboot.cfg > "$OUT/p.conf0"
python3 - "$OUT/p.conf0" "$OUT/p.conf" <<'EOF'
import sys
lines = open(sys.argv[1], encoding="latin1").read().split("\n")
out, inb = [], False
for l in lines:
    if l.startswith("entry "):
        inb = "(update)" in l
    if inb and l.strip().startswith("cmdline "):
        l = l.replace(" initsh", " abpanic initsh", 1)
    out.append(l)
open(sys.argv[2], "w", encoding="latin1").write("\n".join(out))
EOF
grep -qa abpanic "$OUT/p.conf" && ok "abpanic word on entry B" || bad "could not inject the fault"
esp_put "$OUT/p.conf" osboot.cfg
for b in 2 3 4; do
    ESP_KEEP=1 OTA_NETZ="$NETZ" OUT="$OUT" bash tools/install/oneshot.sh "p$b" platte "exit" 300 > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/p$b.txt" 2>/dev/null
done
for b in 2 3 4; do
    if [ "$b" = 4 ]; then # the third attempt gives up (rolls back) instead of counting
        hat "$OUT/p$b.txt" "ab: TRIAL failed" "boot $((b-1)) of the trial kernel reached ab_boot (gives up)"
    else
        hat "$OUT/p$b.txt" "ab: gen=" "boot $((b-1)) of the trial kernel reached ab_boot"
    fi
    # osboot's try counter allows two tries of slot B: the third boot already starts slot A
    if [ "$b" = 4 ]; then
        gleich "boot $((b-1)) is back on the OLD kernel" "$(commit_of "$OUT/p$b.txt")" "$OLD"
    else
        gleich "boot $((b-1)) runs the NEW kernel" "$(commit_of "$OUT/p$b.txt")" "$NEW"
    fi
    hatnicht "$OUT/p$b.txt" "glogin: ready" "boot $((b-1)) never reached the desktop (fault)"
done
hat "$OUT/p4.txt" "ab: TRIAL failed" "third attempt: trial declared failed"
hat "$OUT/p4.txt" "ab: esp: default set to 1" "kernel puts the loader back on slot A"
gleich "ESP now reads default 1" "$(conf_default)" "1"
rc=$(lauf p5 "cat /users/gate2.txt;ota system confirm;ota system status;cat /system/SYSVERSION;cat /bin/gate-ovl.txt;shasum /bin/gate-big.txt;ls /bin;exit" keep)
hat "$OUT/p5.txt" "system: overlay restored" "lost trial: overlay restored"
hat "$OUT/p5.txt" "OVERLAY-OLD-CONTENT" "lost trial: old /bin file is back"
hat "$OUT/p5.txt" "$H_BIG_OLD" "lost trial: old big file is back"
# the boot log lists /bin BEFORE the restore: judge only the command output (from `ota system confirm` on)
sed -n '/^osum\$ ota system confirm/,$p' "$OUT/p5.txt" > "$OUT/p5.cmd"
hatnicht "$OUT/p5.cmd" "gate-new.txt" "lost trial: the new file is gone"
gleich "after the rollback the OLD kernel runs" "$(commit_of "$OUT/p5.txt")" "$OLD"
hat "$OUT/p5.txt" "$SEED" "user file written before the update survived the failed update"
hat "$OUT/p5.txt" "system: trial kernel was rolled back, update dropped" "update dropped"
hat "$OUT/p5.txt" "system: no update pending" "no pending record left"
hat "$OUT/p5.txt" "00000100" "SYSVERSION unchanged (100)"
gleich "slot A is still the old kernel" "$(esp_sha osum.mb)" "$OLDSHA"

echo
fi
if want 6; then
echo "== 6. counter-proof: an update that is not newer =="
fresh_disk
dienst "$OUT/feed-old" || bad "feed does not start"
rc=$(lauf o1 "ota system apply;ota system status;exit")
hat "$OUT/o1.txt" "system: up to date" "build 100 is not newer than 100"
esp_has osum-b.mb && bad "slot B written for an old build" || ok "no slot B"
dienst_aus

echo
fi
if want 8; then
echo "== 8. stage 2 raw: /bin overlay without gzip, apply swaps the files, old ones kept in /system/old =="
fresh_disk
dienst "$OUT/feed-raw" || bad "feed does not start"
rc=$(lauf r1 "cat /bin/gate-ovl.txt;ota system apply;ota system status;shasum /bin/ota;cat /bin/gate-ovl.txt;cat /bin/gate-new.txt;shasum /bin/gate-big.txt /bin/gate-rnd.bin;cat /system/old/gate-ovl.txt;cat /system/SYSOVL;exit")
hat "$OUT/r1.txt" "OVERLAY-OLD-CONTENT" "before apply: the old /bin file"
hat "$OUT/r1.txt" "system: overlay files verified: 5" "5 overlay files verified"
hat "$OUT/r1.txt" "OVERLAY-NEW-CONTENT" "after apply: /bin has the new content"
hat "$OUT/r1.txt" "BRAND-NEW-FILE" "after apply: a brand-new /bin file exists"
hat "$OUT/r1.txt" "$H_BIG_NEW" "big text file (270 KB) is byte-identical"
hat "$OUT/r1.txt" "$H_RND_NEW" "incompressible file is byte-identical"
hat "$OUT/r1.txt" "1gate-ovl.txt" "journal says the file pre-existed"
hat "$OUT/r1.txt" "0gate-new.txt" "journal says the file is new"
hat "$OUT/r1.txt" "$H_OTA" "running /bin/ota was renamed + replaced (byte-identical)"
hat "$OUT/r1.txt" "system: pending trial of build" "the NEW /bin/ota still runs after the swap (status)"
dienst_aus
fi

if want 9; then
echo "== 9. stage 2 negative: wrong overlay hash in a signed list =="
fresh_disk
dienst "$OUT/feed-badovl" || bad "feed does not start"
rc=$(lauf b1 "ota system apply;cat /bin/gate-ovl.txt;ota system status;exit")
hat "$OUT/b1.txt" "ota: overlay file download or check failed" "bad overlay hash refused"
hatnicht "$OUT/b1.txt" "system: staged" "nothing staged"
hat "$OUT/b1.txt" "OVERLAY-OLD-CONTENT" "/bin untouched"
esp_has osum-b.mb && bad "slot B written" || ok "no slot B (overlay is checked before the kernel)"
dienst_aus
fi

if want 10; then
echo "== 10. stage 2 negative: gz with a flipped bit (transport hash matches, gunzip CRC must refuse) =="
fresh_disk
dienst "$OUT/feed-badgz" || bad "feed does not start"
rc=$(lauf z1 "ota system apply;cat /bin/gate-ovl.txt;ota system status;exit")
hat "$OUT/z1.txt" "ota: overlay file download or check failed" "corrupt gz refused"
hatnicht "$OUT/z1.txt" "system: staged" "nothing staged"
hat "$OUT/z1.txt" "OVERLAY-OLD-CONTENT" "/bin untouched"
esp_has osum-b.mb && bad "slot B written" || ok "no slot B"
dienst_aus
fi

if want 11; then
echo "== 11. stage 2 power cut: journal + half-moved file, no pending note -> restored by the next confirm =="
fresh_disk
rc=$(lauf c1 "mkdir /system/old;mv /bin/gate-ovl.txt /system/old/gate-ovl.txt;echo 1gate-ovl.txt > /system/SYSOVL;ota system confirm;cat /bin/gate-ovl.txt;exit")
hat "$OUT/c1.txt" "system: overlay restored" "restore ran"
hat "$OUT/c1.txt" "OVERLAY-OLD-CONTENT" "the old file is back in /bin"
fi

if want 12; then
echo "== 12. stage 2 free-space precheck: overlay claims 200 MB on a 96 MiB disk -> refused before any download =="
fresh_disk
dienst "$OUT/feed-huge" || bad "feed does not start"
rc=$(lauf f1 "ota system apply;cat /bin/gate-ovl.txt;ota system status;exit")
hat "$OUT/f1.txt" "ota: not enough free space for the overlay files" "precheck refuses"
hatnicht "$OUT/f1.txt" "system: staged" "nothing staged"
hat "$OUT/f1.txt" "OVERLAY-OLD-CONTENT" "/bin untouched"
esp_has osum-b.mb && bad "slot B written" || ok "no slot B"
dienst_aus
fi

if want 7; then
echo "== 7. periodic system check of the service (ota service 1 system): finds, notes, notifies once, pre-downloads, installs nothing =="
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf p1 "ota set auto ja;ota service 1 system;cat /system/sys.stand;cat /system/sys.notified;cat /system/sys.notes;exit")
hat "$OUT/p1.txt" "phase=downloaded" "service check: the build was pre-downloaded (phase downloaded)"
hat "$OUT/p1.txt" "size=" "service check: sys.stand carries the download size"
hat "$OUT/p1.txt" "there=200" "service check: the offered build is 200"
hat "$OUT/p1.txt" "00000200" "service check: build 200 is marked as notified"
hat "$OUT/p1.txt" "Gate build: new kernel" "service check: the changelog was fetched (sys.notes)"
hatnicht "$OUT/p1.txt" "system: update available" "service check is quiet (no console chatter)"
esp_has osum-b.mb && ok "periodic check pre-downloaded the kernel as slot B (not armed)" || bad "periodic check did not pre-download slot B"
gleich "pre-download slot B hash == signed hash" "$(esp_sha osum-b.mb)" "$KSHA"
gleich "pre-download left slot A alone" "$(esp_sha osum.mb)" "$OLDSHA"
[ "$(conf_default)" = "2" ] && bad "periodic check armed slot B (default 2)" || ok "periodic check leaves default alone (not 2: '$(conf_default)')"
dienst_aus
# the same service against a feed with an old build: stays current, no notification marker
fresh_disk
dienst "$OUT/feed-old" || bad "feed does not start"
rc=$(lauf p2 "ota set auto ja;ota service 1 system;cat /system/sys.stand;cat /system/sys.notified;exit")
hat "$OUT/p2.txt" "phase=current" "service check on a not-newer feed: phase current"
hatnicht "$OUT/p2.txt" "00000100" "... and no notification marker (no build number written)"
dienst_aus

fi

if want 12; then
echo "== 12. live apply (same kernel): overlay swapped in at once, no slot B, no restart, running launcher ended =="
fresh_disk
mkdir -p "$OUT/ovl-live"
printf 'LIVE-NEW-CONTENT\n' > "$OUT/ovl-live/gate-ovl.txt"
[ -f "$OUT/bin/sleep" ] && cp "$OUT/bin/sleep" "$OUT/ovl-live/launcher" || bad "no built sleep for the launcher stand-in"
pubt "$OUT/img-old" "$OUT/feed-live" dev --count 300 --overlay "$OUT/ovl-live" --gz && ok "live feed: build 300, kernel identical to slot A, 2 overlay files" || { cat "$OUT/pub.log"; bad "publish live"; }
gleich "the offered kernel is byte-identical to slot A" "$(sha256sum "$OUT/img-old/osum.mb" | cut -d' ' -f1)" "$OLDSHA"
dienst "$OUT/feed-live" && ok "feed up" || bad "feed does not start"
rc=$(lauf l1 "cp /bin/sleep /bin/launcher;chmod 755 /bin/launcher;/bin/launcher 600 &;ps;ota system search;ota system apply;ps;cat /bin/gate-ovl.txt;cat /system/SYSVERSION;cat /system/sys.stand;ota system status;ls /system/old;exit")
sed -n '/^osum\$ ps/,/^osum\$ ota system search/p' "$OUT/l1.txt" > "$OUT/l1.ps1"
sed -n '/^osum\$ ota system apply/,$p' "$OUT/l1.txt" > "$OUT/l1.after"
sed -n '/^osum\$ ota system apply/,/^osum\$ ps/p' "$OUT/l1.txt" > "$OUT/l1.apply"
[ "$(grep -aEc 'user +[0-9]+ +[0-9]+ .*launcher' "$OUT/l1.ps1")" -ge 1 ] && ok "before the update a task named launcher runs" || bad "the launcher stand-in is not running before the update"
hat "$OUT/l1.apply" "system: applied, no restart needed" "apply says applied, no restart needed"
hat "$OUT/l1.apply" "system: shell program restarted: launcher" "the running launcher was ended for the supervisor"
hatnicht "$OUT/l1.apply" "staged in slot B" "no slot B staging"
hatnicht "$OUT/l1.apply" "system: restarting" "no restart"
# a killed task stays a zombie until its parent (here the test shell, on the desktop the supervisor) waits for it
sed -n '/^osum\$ ps/,$p' "$OUT/l1.after" | grep -aE 'user +[0-9]+ +[0-9]+ .*launcher' | grep -avq ' zombie ' && bad "launcher task still alive after the update" || ok "after the update no live launcher task is left"
sed -n '/^osum\$ ps/,$p' "$OUT/l1.after" | grep -aqE ' zombie .*launcher' && ok "the old launcher task is a zombie (killed, waiting for its parent)" || bad "no zombie launcher after the update (was it ended?)"
hat "$OUT/l1.after" "LIVE-NEW-CONTENT" "the new /bin file is there in the SAME boot"
hat "$OUT/l1.after" "00000300" "SYSVERSION is 300 at once"
hat "$OUT/l1.after" "phase=applied" "sys.stand says phase applied (Settings shows: no restart needed)"
hat "$OUT/l1.after" "system: overlay committed" "overlay committed (journal dropped)"
hat "$OUT/l1.after" "system: no update pending" "nothing pending"
esp_has osum-b.mb && bad "slot B written" || ok "no slot B on the ESP"
[ "$(conf_default)" = "2" ] && bad "boot default armed slot B (2)" || ok "boot default not armed for slot B ('$(conf_default)')"
gleich "slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
rc=$(lauf l2 "cat /system/SYSVERSION;cat /bin/gate-ovl.txt;ota system search;ota system status;exit" keep)
gleich "next boot runs the same kernel" "$(commit_of "$OUT/l2.txt")" "$OLD"
hat "$OUT/l2.txt" "00000300" "SYSVERSION 300 survives the reboot"
hat "$OUT/l2.txt" "LIVE-NEW-CONTENT" "the new file survives the reboot"
hat "$OUT/l2.txt" "system: up to date" "search now says up to date"
dienst_aus

fi

if want 13; then
echo "== 13. trust-root delivery (sysfile roots): good bundle replaces /etc/ssl/roots.pem, bad hash and unparsable block refused =="
fresh_disk
cat "$OUT/certs/ca.pem" "$OUT/certs/fremd-ca.pem" > "$OUT/roots-good.pem"
{ cat "$OUT/certs/ca.pem"; printf -- '-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n'; } > "$OUT/roots-junk.pem"
pubt "$OUT/img-old" "$OUT/feed-roots" dev --count 400 --roots "$OUT/roots-good.pem" --gz && ok "roots feed: build 400, kernel identical to slot A, roots bundle with 2 roots" || { cat "$OUT/pub.log"; bad "publish roots"; }
pubt "$OUT/img-old" "$OUT/feed-roots-bad" dev --count 400 --roots "$OUT/roots-good.pem" --bad-roots-hash && ok "roots feed with a wrong bundle hash" || bad "publish roots bad hash"
pubt "$OUT/img-old" "$OUT/feed-roots-junk" dev --count 400 --roots "$OUT/roots-junk.pem" && ok "roots feed with an unparsable block" || bad "publish roots junk"
grep -qa "^sysfile.roots" "$OUT/feed-roots/system/dev/VERZEICHNIS" && grep -qa "^sysgz.roots" "$OUT/feed-roots/system/dev/VERZEICHNIS" && ok "list carries sysfile roots + sysgz roots" || bad "list lacks the roots lines"
dienst "$OUT/feed-roots" && ok "feed up" || bad "feed does not start"
rc=$(lauf r1 "rootsctl check;ota system search;ota system apply;rootsctl check;ls /etc/ssl;cat /system/SYSVERSION;ota system search;ota system status;exit")
sed -n '/^osum\$ rootsctl check/,/^osum\$ ota system search/p' "$OUT/r1.txt" | head -20 > "$OUT/r1.before"
sed -n '/^osum\$ ota system apply/,$p' "$OUT/r1.txt" > "$OUT/r1.after"
hat "$OUT/r1.before" "BLOCKS 1" "before: the store holds 1 root"
hat "$OUT/r1.after" "system: trust roots updated" "apply reports the trust roots updated"
hat "$OUT/r1.after" "APPLIED 2" "rootsctl applied 2 roots"
hat "$OUT/r1.after" "BLOCKS 2" "after: the store holds 2 roots"
hat "$OUT/r1.after" "roots.pem.prev" "the previous store is kept as roots.pem.prev"
hatnicht "$OUT/r1.after" "trust roots not updated" "no failure message"
hat "$OUT/r1.after" "00000400" "SYSVERSION grows to 400"
hat "$OUT/r1.after" "system: up to date" "TLS still works against the new store (search after apply)"
fresh_disk
dienst "$OUT/feed-roots-bad" && ok "feed up (bad bundle hash)" || bad "feed does not start"
rc=$(lauf r2 "ota system search;ota system apply;rootsctl check;ls /etc/ssl;ls /system/new;exit")
sed -n '/^osum\$ ota system apply/,$p' "$OUT/r2.txt" > "$OUT/r2.after"
hat "$OUT/r2.after" "ota: trust roots not updated" "counter-proof: wrong bundle hash -> reported, not applied"
hatnicht "$OUT/r2.after" "system: trust roots updated" "counter-proof: no success message"
hat "$OUT/r2.after" "BLOCKS 1" "counter-proof: the store still holds 1 root"
hatnicht "$OUT/r2.after" "roots.pem.prev" "counter-proof: no .prev written"
fresh_disk
dienst "$OUT/feed-roots-junk" && ok "feed up (unparsable block)" || bad "feed does not start"
rc=$(lauf r3 "ota system search;ota system apply;rootsctl check;ls /etc/ssl;exit")
sed -n '/^osum\$ ota system apply/,$p' "$OUT/r3.txt" > "$OUT/r3.after"
hat "$OUT/r3.after" "rootsctl: refused" "counter-proof: a bundle with an unparsable block is refused by rootsctl"
hat "$OUT/r3.after" "ota: trust roots not updated" "counter-proof: reported"
hat "$OUT/r3.after" "BLOCKS 1" "counter-proof: the store still holds 1 root"
dienst_aus

fi

if want 14; then
echo "== 14. absolute overlay targets + syslink: /etc, /usr/share, /apps/<x>.osp/start as a link of a new /bin file =="
fresh_disk
rm -rf "$OUT/ovl-abs"; mkdir -p "$OUT/ovl-abs/etc" "$OUT/ovl-abs/usr/share/gate"
[ -f "$OUT/bin/echo" ] && cp "$OUT/bin/echo" "$OUT/ovl-abs/gate-abs" || bad "no built echo for the link target"
printf 'ABS-CONF-NEW\n' > "$OUT/ovl-abs/etc/gate.conf"
printf 'ABS-SHARE-NEW\n' > "$OUT/ovl-abs/usr/share/gate/msg.txt"
printf '/apps/gate.osp/start /bin/gate-abs\n' > "$OUT/abs.links"
pubt "$OUT/img-old" "$OUT/feed-abs" dev --count 500 --overlay "$OUT/ovl-abs" --links "$OUT/abs.links" --gz && ok "abs feed: build 500, 3 overlay files, 1 syslink" || { cat "$OUT/pub.log"; bad "publish abs"; }
grep -qa "^syslink" "$OUT/feed-abs/system/dev/VERZEICHNIS" && ok "list carries the syslink line" || bad "list lacks the syslink line"
grep -aq "/etc/gate.conf" "$OUT/feed-abs/system/dev/VERZEICHNIS" && ok "list carries the absolute /etc target" || bad "list lacks the absolute target"
dienst "$OUT/feed-abs" && ok "feed up" || bad "feed does not start"
rc=$(lauf a1 "ota system search;ota system apply;cat /etc/gate.conf;cat /usr/share/gate/msg.txt;/apps/gate.osp/start LINK-WORKS;gate-abs BIN-WORKS;cat /system/SYSVERSION;ota system status;exit")
sed -n '/^osum\$ ota system apply/,$p' "$OUT/a1.txt" > "$OUT/a1.after"
hat "$OUT/a1.after" "system: applied, no restart needed" "apply says applied"
hat "$OUT/a1.after" "ABS-CONF-NEW" "/etc/gate.conf written"
hat "$OUT/a1.after" "ABS-SHARE-NEW" "/usr/share/gate/msg.txt written"
hat "$OUT/a1.after" "LINK-WORKS" "/apps/gate.osp/start runs the new /bin file"
hat "$OUT/a1.after" "BIN-WORKS" "/bin/gate-abs runs"
hat "$OUT/a1.after" "00000500" "SYSVERSION is 500"
hat "$OUT/a1.after" "system: overlay committed" "overlay committed"
rc=$(lauf a2 "cat /etc/gate.conf;/apps/gate.osp/start AFTER-REBOOT;ota system search;exit" keep)
hat "$OUT/a2.txt" "ABS-CONF-NEW" "absolute file survives the reboot"
hat "$OUT/a2.txt" "AFTER-REBOOT" "the syslink survives the reboot"
hat "$OUT/a2.txt" "system: up to date" "search says up to date"
fresh_disk
rc=$(lauf a3 "ls /apps;cat /etc/gate.conf;exit")
hatnicht "$OUT/a3.txt" "gate.osp" "counter-proof: without the update no gate app folder exists"
hatnicht "$OUT/a3.txt" "ABS-CONF-NEW" "counter-proof: without the update no /etc/gate.conf"
printf 'x\n' > "$OUT/ovl-abs/etc/Bad Name"
mkdir -p "$OUT/ovl-abs/root"; printf 'x\n' > "$OUT/ovl-abs/root/evil"
pubt "$OUT/img-old" "$OUT/feed-abs-bad" dev --count 501 --overlay "$OUT/ovl-abs" --gz && bad "publisher accepted /root and a name with a space" || ok "counter-proof: publisher refuses /root and a bad name"
dienst_aus

fi

if want 15; then
echo "== 15. detached apply (ota system apply bg): running/done/failed, second call refused, stale state released, force =="
fresh_disk
rm -rf "$OUT/ovl-bg"; mkdir -p "$OUT/ovl-bg"
printf 'BG-NEW-CONTENT\n' > "$OUT/ovl-bg/gate-bg.txt"
head -c 3000000 /dev/urandom > "$OUT/ovl-bg/gate-bgbig.bin"
pubt "$OUT/img-old" "$OUT/feed-bg" dev --count 600 --overlay "$OUT/ovl-bg" --gz && ok "bg feed: build 600, kernel identical to slot A, 3 MB incompressible overlay file" || { cat "$OUT/pub.log"; bad "publish bg"; }
dienst "$OUT/feed-bg" && ok "feed up" || bad "feed does not start"
rc=$(lauf g1 "ota system apply bg;echo ==SECOND;ota system apply bg;echo ==STATE1;cat /system/sys.apply;echo ==PS;ps;echo ==WAIT;sleep 30;echo ==STATE2;cat /system/sys.apply;echo ==LOG;cat /var/log/ota-apply.log;echo ==FILE;cat /bin/gate-bg.txt;cat /system/SYSVERSION;echo ==STATUS;ota system status;exit")
sed -n '/^osum\$ ota system apply bg/,/==STATE1/p' "$OUT/g1.txt" > "$OUT/g1.start"
sed -n '/^==STATE1/,/^==PS/p' "$OUT/g1.txt" > "$OUT/g1.state1"
sed -n '/^==PS/,/^==WAIT/p' "$OUT/g1.txt" > "$OUT/g1.ps"
sed -n '/^==STATE2/,/^==LOG/p' "$OUT/g1.txt" > "$OUT/g1.state2"
sed -n '/^==LOG/,/^==FILE/p' "$OUT/g1.txt" > "$OUT/g1.log"
sed -n '/^==FILE/,$p' "$OUT/g1.txt" > "$OUT/g1.after"
hat "$OUT/g1.start" "system: apply started in the background" "first call returns at once and starts the apply in the background"
hat "$OUT/g1.start" "system: an apply is already running" "second call during the run is refused"
hat "$OUT/g1.state1" "state=running pid=" "state file says running and carries the task id"
PIDG=$(grep -ao 'state=running pid=[0-9]*' "$OUT/g1.state1" | head -1 | sed 's/.*pid=//')
[ -n "$PIDG" ] && grep -aEq "^ *$PIDG +[0-9]+ +[a-z]+ +user .* ota\\s*$" "$OUT/g1.ps" && ok "ps shows the task $PIDG named ota" || bad "no ota task with the pid from the state file ($PIDG)"
hat "$OUT/g1.state2" "state=done" "after the run the state is done"
hat "$OUT/g1.log" "system: applied, no restart needed" "log carries the apply output"
hat "$OUT/g1.after" "BG-NEW-CONTENT" "the new /bin file is there"
hat "$OUT/g1.after" "00000600" "SYSVERSION is 600"
hat "$OUT/g1.after" "system: apply done" "ota system status shows the finished apply"
hat "$OUT/g1.after" "system: apply log:" "ota system status shows the log"
hatnicht "$OUT/g1.after" "is stale" "finished state is not reported as stale"
rc=$(lauf g2 "echo state=running > /system/sys.apply;ota system apply bg;echo ==CASE2;echo state=running pid=9999999 > /system/sys.apply;ota system status;echo ==CASE2B;ota system apply bg;sleep 15;cat /system/sys.apply;echo ==CASE3;echo state=running > /system/sys.apply;ota system apply bg force;sleep 15;cat /system/sys.apply;echo ==END;exit" keep)
sed -n '/^osum\$ echo state=running > /,/^==CASE2$/{p;/^==CASE2$/q}' "$OUT/g2.txt" > "$OUT/g2.c1"
sed -n '/^==CASE2$/,/^==CASE2B/p' "$OUT/g2.txt" > "$OUT/g2.c2"
sed -n '/^==CASE2B/,/^==CASE3/p' "$OUT/g2.txt" > "$OUT/g2.c2b"
sed -n '/^==CASE3/,/^==END/p' "$OUT/g2.txt" > "$OUT/g2.c3"
hat "$OUT/g2.c1" "system: an apply is already running" "a running state without a task id is respected (refused)"
hatnicht "$OUT/g2.c1" "started in the background" "refused call starts nothing"
hat "$OUT/g2.c2" "is stale" "status reports a running state whose task is gone as stale"
hat "$OUT/g2.c2b" "the previous apply died" "stale state is released by the next call"
hat "$OUT/g2.c2b" "started in the background" "after the stale release the apply starts"
grep -aEq "state=(done|failed)" "$OUT/g2.c2b" && ok "released run ends in a final state" || bad "released run never left state=running"
hat "$OUT/g2.c3" "started in the background" "force starts despite a running state"
grep -aEq "state=(done|failed)" "$OUT/g2.c3" && ok "forced run ends in a final state" || bad "forced run never left state=running"
# An update cut off by a power loss leaves its mark behind; one without a task number is respected for ever.
rc=$(lauf g3 "echo state=running > /system/sys.apply;ota system apply bg;echo ==BOOT;ota set auto false;ota boot;echo ==AFTER;ota system apply bg;sleep 15;exit" keep)
sed -n '/^osum\$ echo state=running > /,/^==BOOT$/{p;/^==BOOT$/q}' "$OUT/g3.txt" > "$OUT/g3.before"
sed -n '/^==AFTER$/,$p' "$OUT/g3.txt" > "$OUT/g3.after"
hat "$OUT/g3.before" "system: an apply is already running" "the mark left behind blocks the update"
hat "$OUT/g3.after" "started in the background" "the boot step drops the mark of the last boot, the update starts"
rc=$(lauf g4 "echo gen=00000001 vor=00000000 v=01 ok=0 > /system/TRIAL;ota system apply;exit" keep)
hat "$OUT/g4.txt" "a trial is running or pending" "counter-proof: a trial this boot belongs to still refuses the update"
dienst "$OUT/feed-badsig" || bad "feed does not start"
fresh_disk
rc=$(lauf bg3 "ota system apply bg;sleep 15;echo ==RAW;cat /system/sys.apply;echo ==STATE;cat /system/sys.apply;echo ==LOG;cat /var/log/ota-apply.log;echo ==FILE;cat /bin/gate-bg.txt;echo ==STATUS;ota system status;exit")
sed -n '/^==STATE/,/^==LOG/p' "$OUT/bg3.txt" > "$OUT/bg3.state"
sed -n '/^==LOG/,/^==FILE/p' "$OUT/bg3.txt" > "$OUT/bg3.log"
hat "$OUT/bg3.state" "state=failed" "a failing apply (bad signature) ends in state=failed"
[ "$(wc -c < "$OUT/bg3.log")" -gt 40 ] && ok "failure text is in the log" || bad "log of the failed apply is empty"
hatnicht "$OUT/bg3.txt" "BG-NEW-CONTENT" "counter-proof: nothing installed by the failed apply"
dienst_aus
fi

if want 16; then
echo "== 16. dual-boot ESP: kernel in a subfolder -> slot B beside it =="
fresh_disk
dienst "$OUT/feed-good" && ok "feed up" || bad "feed does not start"
rc=$(lauf d0 "exit")
esp_get osum.mb > "$OUT/d.kernel"
esp_get osboot.cfg > "$OUT/d.conf0"
mmd -i "$ESP" ::/EFI ::/EFI/prod 2>/dev/null
mcopy -o -i "$ESP" "$OUT/d.kernel" ::/EFI/prod/osum.mb
mdel -i "$ESP" ::/osum.mb
python3 - "$OUT/d.conf0" "$OUT/d.conf" <<'PYEOF'
import sys
t = open(sys.argv[1], encoding="latin1").read().replace("kernel /osum.mb", "kernel /EFI/prod/osum.mb")
if not t.endswith("\n"):
    t += "\n"
open(sys.argv[2], "w", encoding="latin1").write(t)
PYEOF
esp_put "$OUT/d.conf" osboot.cfg
rc=$(lauf d1 "ota system apply restart;exit" keep)
hat "$OUT/d1.txt" "system: staged in slot B" "apply stages slot B in the subfolder layout"
esp_has EFI/prod/osum-b.mb && ok "slot B lives beside slot A (EFI/prod/osum-b.mb)" || bad "no EFI/prod/osum-b.mb"
esp_has osum-b.mb && bad "slot B landed in the ESP root" || ok "nothing written to the ESP root"
gleich "slot B hash == signed hash" "$(esp_sha EFI/prod/osum-b.mb)" "$KSHA"
gleich "slot A untouched" "$(esp_sha EFI/prod/osum.mb)" "$OLDSHA"
gleich "boot default is 2" "$(conf_default)" "2"
esp_get osboot.cfg | grep -qa 'kernel /EFI/prod/osum-b.mb' && ok "entry B points at EFI/prod/osum-b.mb" || bad "entry B path wrong"
rc=$(lauf d2 "ota system status;exit" keep)
gleich "trial boot runs the NEW kernel" "$(commit_of "$OUT/d2.txt")" "$NEW"
gzip -9 -n -c "$OUT/img-old/osum.mb" > "$OUT/stale.gz"
esp_put "$OUT/stale.gz" EFI/prod/osum.mb.gz
esp_has EFI/prod/osum.mb.gz && ok "precondition: stale EFI/prod/osum.mb.gz planted before confirm" || bad "could not plant the stale gz in the subfolder"
rc=$(lauf d3 "ota system confirm;ota system status;exit" keep)
hat "$OUT/d3.txt" "system: new kernel confirmed and promoted to slot A" "confirm promotes B -> A in the subfolder"
gleich "slot A == new kernel" "$(esp_sha EFI/prod/osum.mb)" "$KSHA"
esp_has EFI/prod/osum.mb.gz && bad "stale EFI/prod/osum.mb.gz survived the kernel copy" || ok "stale gz in the subfolder removed by the kernel copy"
gleich "boot default back to 1" "$(conf_default)" "1"
dienst_aus
fi

if want 17; then
echo "== 17. split overlay file: parts fetched one by one, joined by sha256 into /bin, cut line, bad join hash =="
fresh_disk
rm -rf "$OUT/ovl-split"; mkdir -p "$OUT/ovl-split"
python3 - "$OUT" <<'PYEOF'
import random, sys
o = sys.argv[1]
r = random.Random(17)
elf = open(o + "/bin/echo", "rb").read()
pad = b"".join(r.randbytes(60000) + bytes(90000) for _ in range(10))
open(o + "/ovl-split/gate-split", "wb").write(elf + pad)
PYEOF
H_SPLIT=$(h "$OUT/ovl-split/gate-split")
printf '/apps/gsplit.osp/start /bin/gate-split\n' > "$OUT/split.links"
pubt "$OUT/img-old" "$OUT/feed-split" dev --count 600 --overlay "$OUT/ovl-split" --links "$OUT/split.links" --gz --split-gz 200000 && ok "split feed: build 600" || { cat "$OUT/pub.log"; bad "publish split"; }
pubt "$OUT/img-old" "$OUT/feed-splitbad" dev --count 600 --overlay "$OUT/ovl-split" --links "$OUT/split.links" --gz --split-gz 200000 --bad-split-hash && ok "split feed with a wrong join hash" || bad "publish splitbad"
NPARTS=$(grep -ac "^sysfile.file.*gate-split.p[0-9]" "$OUT/feed-split/system/dev/VERZEICHNIS")
[ "$NPARTS" -ge 4 ] && ok "list carries $NPARTS parts" || bad "list carries only $NPARTS parts"
grep -aq "gate-split$" "$OUT/feed-split/system/dev/VERZEICHNIS" && bad "list still carries the whole file as one entry" || ok "the whole file is not an entry"
grep -aq "^syslink.*gsplit" "$OUT/feed-split/system/dev/VERZEICHNIS" && bad "link left in the list" || ok "link moved into split.list"
MAXGZ=$(ls -l "$OUT"/feed-split/system/dev/*gate-split.p*.gz | awk '{print $5}' | sort -n | tail -1)
[ "$MAXGZ" -le 200000 ] && ok "largest part gz $MAXGZ <= 200000" || bad "part gz $MAXGZ > 200000"
BRK=$(ls "$OUT"/feed-split/system/dev | grep 'gate-split.p002.gz$')
SRV_EXTRA="--abbruch $BRK:50000" dienst "$OUT/feed-split" && ok "feed up (cut line on $BRK)" || bad "feed does not start"
rc=$(lauf s1 "ota system apply;ls /usr/share/split;ls /bin/gate-split;cat /system/SYSVERSION;exit")
hat "$OUT/s1.txt" "ota: overlay file download or check failed" "cut line: apply refused"
hatnicht "$OUT/s1.txt" "split: joined" "cut line: nothing joined"
hatnicht "$OUT/s1.txt" "00000600" "cut line: version not bumped"
dienst "$OUT/feed-split" && ok "feed up (clean line)" || bad "feed does not start"
rc=$(lauf s2 "ota system apply;shasum /bin/gate-split;/bin/gate-split SPLIT-WORKS;/apps/gsplit.osp/start SPLIT-LINK;ls /usr/share/split;cat /system/SYSVERSION;exit" keep)
sed -n '/^osum\$ ota system apply/,$p' "$OUT/s2.txt" > "$OUT/s2.after"
hat "$OUT/s2.after" "split: joined" "apply joined the parts"
hat "$OUT/s2.after" "$H_SPLIT" "joined file is byte-identical (sha256)"
hat "$OUT/s2.after" "SPLIT-WORKS" "joined /bin/gate-split runs"
hat "$OUT/s2.after" "SPLIT-LINK" "link /apps/gsplit.osp/start runs the joined file"
hat "$OUT/s2.after" "00000600" "SYSVERSION is 600"
hatnicht "$OUT/s2.after" "gate-split.p00" "parts removed after the join"
rc=$(lauf s3 "shasum /bin/gate-split;/apps/gsplit.osp/start AFTER-REBOOT;ls /usr/share/split;exit" keep)
hat "$OUT/s3.txt" "$H_SPLIT" "joined file survives the reboot"
hat "$OUT/s3.txt" "AFTER-REBOOT" "link survives the reboot"
fresh_disk
dienst "$OUT/feed-splitbad" && ok "feed up (wrong join hash)" || bad "feed does not start"
rc=$(lauf s4 "ota system apply;ls /bin/gate-split;ls /usr/share/split;exit")
hat "$OUT/s4.txt" "split: join failed for gate-split" "wrong join hash refused"
hatnicht "$OUT/s4.txt" "split: joined" "wrong join hash: nothing joined"
hat "$OUT/s4.txt" "gate-split.p000" "wrong join hash: parts are kept"
dienst_aus
fi

if want 18; then
echo "== 18. large VERZEICHNIS: more than 32 KiB is read whole, over the client buffer is refused loudly =="
rm -rf "$OUT/ovl-many" "$OUT/ovl-toomany"; mkdir -p "$OUT/ovl-many" "$OUT/ovl-toomany"
python3 - "$OUT" <<'PYEOF'
import sys
o = sys.argv[1]
for dirname, count in (("ovl-many", 320), ("ovl-toomany", 2400)):
    for i in range(count):
        open("%s/%s/gate-many-%04d" % (o, dirname, i), "w").write("many %d\n" % i)
PYEOF
pubt "$OUT/img-new" "$OUT/feed-many" dev --count 700 --overlay "$OUT/ovl-many" && ok "feed with 320 overlay entries" || { cat "$OUT/pub.log"; bad "publish many"; }
VZMANY=$(stat -c%s "$OUT/feed-many/system/dev/VERZEICHNIS" 2>/dev/null || echo 0)
[ "$VZMANY" -gt 32768 ] && [ "$VZMANY" -lt 200000 ] && ok "VERZEICHNIS is $VZMANY octets (over the old 32 KiB buffer)" || bad "VERZEICHNIS is $VZMANY octets"
pubt "$OUT/img-new" "$OUT/feed-toomany" dev --count 700 --overlay "$OUT/ovl-toomany" && bad "publisher accepted a VERZEICHNIS over the client limit" || ok "publisher refuses a VERZEICHNIS over the client limit"
hat "$OUT/pub.log" "the client reads at most" "publisher says why"
pubt "$OUT/img-new" "$OUT/feed-toomany" dev --count 700 --overlay "$OUT/ovl-toomany" --no-size-check && ok "oversized feed published with --no-size-check" || { cat "$OUT/pub.log"; bad "publish toomany"; }
fresh_disk
dienst "$OUT/feed-many" || bad "feed does not start"
rc=$(lauf v1 "ota system search;exit")
hat "$OUT/v1.txt" "system: available build 700" "search reads the large list whole and sees build 700"
hatnicht "$OUT/v1.txt" "SIGNATURE OF THE CATALOG WRONG" "large list: signature checked over the whole list"
dienst "$OUT/feed-toomany" || bad "feed does not start"
rc=$(lauf v2 "ota system search;exit")
hat "$OUT/v2.txt" "CATALOG too large for the client buffer" "oversized list refused with a clear message"
hatnicht "$OUT/v2.txt" "system: available build" "oversized list: nothing announced"
dienst_aus
fi

# shared by sections 19 and 29
puba() { # <feed> <name> <elf> <rev> [args]
    local f=$1 n=$2 e=$3 r=$4; shift 4
    python3 tools/ota/publish_app.py "$f" dev --name "$n" --elf "$e" --rev "$r" --key "$OUT/geheim.key" "$@" > "$OUT/puba.log" 2>&1
}
mkfeed() { # <feed>
    rm -rf "$1"
    pubt "$OUT/img-old" "$1" dev --count 100 --gz && ok "base feed $(basename "$1"): stand 100 = SYSVERSION, kernel not newer" || { cat "$OUT/pub.log"; bad "publish $1"; }
}
cp "$OUT/bin/echo" "$OUT/app-good" && cp "$OUT/bin/cat" "$OUT/app-bad" && cp "$OUT/bin/sleep" "$OUT/app-same" || bad "no built echo/cat/sleep"
if want 19; then
echo "== 19. single system apps (sysapp lines): one app updated, kernel and everything else untouched, ABI/signature/hash/self-check counter-proofs =="
APP_KSHA=$(esp_sha osum.mb)
fresh_disk
mkfeed "$OUT/feed-app"
puba "$OUT/feed-app" gateapp "$OUT/app-good" 1 --probe && ok "sysapp gateapp rev 1 (probe) published" || { cat "$OUT/puba.log"; bad "publish gateapp"; }
puba "$OUT/feed-app" sleep "$OUT/app-same" 1 && ok "sysapp sleep rev 1 (byte-identical to the installed one) published" || bad "publish sleep"
grep -qa "^sysapp.gateapp.1.1" "$OUT/feed-app/system/dev/VERZEICHNIS" && ok "list carries the sysapp lines" || bad "sysapp line missing"
dienst "$OUT/feed-app" && ok "feed up" || bad "feed does not start"
rc=$(lauf p1 "shasum /bin/sleep;cat /proc/version;ota system apply;gateapp hello1;shasum /bin/sleep;cat /system/apps.rev;cat /system/SYSVERSION;ls /system/old;ota system apply;exit")
sed -n '/^osum\$ ota system apply/,$p' "$OUT/p1.txt" > "$OUT/p1.after"
SLEEP_BEFORE=$(sed -n '/^osum\$ shasum \/bin\/sleep/,/^osum\$ cat \/proc/p' "$OUT/p1.txt" | grep -aoE '[0-9a-f]{64}' | head -1)
hat "$OUT/p1.txt" " abi 1" "/proc/version reports the kernel ABI"
hat "$OUT/p1.after" "ota: app files staged: 1" "delta: only the changed app is staged (the byte-identical one is skipped)"
hat "$OUT/p1.after" "system: apps updated" "apply reports the apps updated, no restart"
line_has "$OUT/p1.after" "hello1" "the new app runs in the SAME boot"
hat "$OUT/p1.after" "gateapp 1" "revision recorded in /system/apps.rev"
hat "$OUT/p1.after" "00000100" "SYSVERSION unchanged (no kernel stand involved)"
hatnicht "$OUT/p1.after" "staged in slot B" "no slot B"
[ -n "$SLEEP_BEFORE" ] && hat "$OUT/p1.after" "$SLEEP_BEFORE" "the untouched app sleep keeps its bytes" || bad "no sleep hash before"
[ "$(grep -ac "system: up to date" "$OUT/p1.after")" -ge 1 ] && ok "second apply: nothing left to do" || bad "second apply did not say up to date"
esp_has osum-b.mb && bad "slot B written" || ok "no slot B on the ESP"
[ "$(conf_default)" = "2" ] && bad "boot default armed slot B" || ok "boot default not armed ('$(conf_default)')"
gleich "kernel (slot A) untouched" "$(esp_sha osum.mb)" "$APP_KSHA"
rc=$(lauf p2 "cat /system/apps.rev;gateapp hello2;ota system apply;exit" keep)
line_has "$OUT/p2.txt" "hello2" "the app survives the reboot"
hat "$OUT/p2.txt" "gateapp 1" "revision survives the reboot"
dienst_aus

echo "-- 19b. rev 2 whose self-check fails: restored, old app and revision stay"
puba "$OUT/feed-app" gateapp "$OUT/app-bad" 2 --probe && ok "sysapp gateapp rev 2 (broken: cat as app) published" || bad "publish broken rev"
dienst "$OUT/feed-app" && ok "feed up" || bad "feed does not start"
rc=$(lauf p3 "ota system apply;gateapp hello3;cat /system/apps.rev;ls /system/old;exit" keep)
sed -n '/^osum\$ ota system apply/,$p' "$OUT/p3.txt" > "$OUT/p3.after"
hat "$OUT/p3.after" "app self-check failed, previous files restored" "counter-proof: failing self-check -> rolled back"
line_has "$OUT/p3.after" "hello3" "the previous app version still runs"
hat "$OUT/p3.after" "gateapp 1" "revision still 1"
hatnicht "$OUT/p3.after" "system: apps updated" "no success message"
dienst_aus

echo "-- 19c. ABI too new / wrong signature / wrong hash: refused, nothing installed"
fresh_disk
mkfeed "$OUT/feed-abi"; puba "$OUT/feed-abi" gateapp "$OUT/app-good" 1 --abi 2
mkfeed "$OUT/feed-sig"; puba "$OUT/feed-sig" gateapp "$OUT/app-good" 1 --bad-sig
mkfeed "$OUT/feed-hash"; puba "$OUT/feed-hash" gateapp "$OUT/app-good" 1 --bad-hash
dienst "$OUT/feed-abi" && ok "feed up (ABI 2)" || bad "feed does not start"
rc=$(lauf a1 "ota system apply;cat /system/apps.rev;gateapp hello4;exit")
sed -n '/^osum\$ ota system apply/,$p' "$OUT/a1.txt" > "$OUT/a1.after"
hat "$OUT/a1.after" "needs kernel ABI 2" "counter-proof: incompatible ABI named"
hat "$OUT/a1.after" "no app could be installed" "counter-proof: update refused"
line_hasnot "$OUT/a1.after" "hello4" "counter-proof: the app was not installed"
dienst "$OUT/feed-sig" && ok "feed up (bad signature)" || bad "feed does not start"
rc=$(lauf a2 "ota system apply;gateapp hello5;exit")
sed -n '/^osum\$ ota system apply/,$p' "$OUT/a2.txt" > "$OUT/a2.after"
hat "$OUT/a2.after" "SIGNATURE" "counter-proof: broken signature rejected"
line_hasnot "$OUT/a2.after" "hello5" "counter-proof: nothing installed"
dienst "$OUT/feed-hash" && ok "feed up (bad hash)" || bad "feed does not start"
rc=$(lauf a3 "ota system apply;gateapp hello6;exit")
sed -n '/^osum\$ ota system apply/,$p' "$OUT/a3.txt" > "$OUT/a3.after"
hat "$OUT/a3.after" "overlay file download or check failed" "counter-proof: wrong file hash refused"
line_hasnot "$OUT/a3.after" "hello6" "counter-proof: nothing installed"
dienst_aus
fi

if want 21; then
echo "== 21. loader switch: three EFI paths, honest status, apply refused without osboot files =="
# A loader that knows the probation protocol is never overwritten unproven (tools/loaderupdate),
# so the old install of this section needs one that does not.
bash tools/bootloader/build-ref.sh "$OSB_PRE_PROBATION_REF" "$OUT/old-loader.efi" > "$OUT/old-loader.log" 2>&1 \
    || bad "old osboot build"
old_loader_disk() {
    fresh_disk
    LDR_OLD=$(sha256sum "$OUT/old-loader.efi" | cut -d' ' -f1)
    LDR_OSB=$(sha256sum "$OUT/osboot-stand-in.efi" | cut -d' ' -f1)
    mmd -i "$ESP" ::EFI/xoffi ::EFI/orientos ::EFI/limine > /dev/null 2>&1
    for d in BOOT limine xoffi orientos; do esp_put "$OUT/old-loader.efi" "EFI/$d/BOOTX64.EFI"; done
}
old_loader_disk
gleich "fixture: EFI/BOOT is the old loader" "$(esp_sha EFI/BOOT/BOOTX64.EFI)" "$LDR_OLD"

rc=$(lauf ld1 "ota system loader status;ota system loader osboot;ota system loader status;exit" keep)
sed -n '/^osum\$ ota system loader status/,$p' "$OUT/ld1.txt" > "$OUT/ld1.after"
line_has "$OUT/ld1.after" "loader: osboot not active" "stale osboot.cfg alone does not make status claim osboot"
line_has "$OUT/ld1.after" "loader: osboot installed" "switch reported"
line_has "$OUT/ld1.after" "loader: osboot active" "status after the switch: osboot"
for d in BOOT xoffi orientos; do
    gleich "EFI/$d is osboot" "$(esp_sha EFI/$d/BOOTX64.EFI)" "$LDR_OSB"
done
esp_has EFI/limine/BOOTX64.EFI && bad "limine fallback left on the ESP" || ok "limine fallback removed"
esp_get osboot.cfg | grep -q '^entry ' && ok "existing osboot.cfg kept (entries intact)" || bad "osboot.cfg lost its entries"
esp_has osboot.logo && ok "osboot.logo present" || bad "osboot.logo missing"

rc=$(lauf ld2 "ota system loader osboot;ota system loader status;exit" keep)
sed -n '/^osum\$ ota system loader osboot/,$p' "$OUT/ld2.txt" > "$OUT/ld2.after"
hatnicht "$OUT/ld2.after" "loader: osboot installed" "second switch is a no-op"
line_has "$OUT/ld2.after" "loader: osboot active" "status stays osboot"

old_loader_disk
rc=$(lauf ld3 "mv /usr/share/osboot/osboot.efi /users/osboot.efi;ota system loader osboot;ota system loader status;exit" keep)
sed -n '/^osum\$ mv /,$p' "$OUT/ld3.txt" > "$OUT/ld3.after"
hat "$OUT/ld3.after" "loader: osboot files missing, loader unchanged" "switch refused without the osboot files"
line_has "$OUT/ld3.after" "loader: osboot not active" "status stays not active"
for d in BOOT xoffi orientos; do
    gleich "EFI/$d untouched" "$(esp_sha EFI/$d/BOOTX64.EFI)" "$LDR_OLD"
done
esp_has osboot.logo && bad "osboot.logo written despite the refusal" || ok "no osboot.logo after the refusal"

old_loader_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf ld4 "mv /usr/share/osboot/osboot.efi /users/osboot.efi;ota system apply;ota system status;exit" keep)
sed -n '/^osum\$ mv /,$p' "$OUT/ld4.txt" > "$OUT/ld4.after"
hat "$OUT/ld4.after" "loader: osboot files missing, loader unchanged" "apply refuses to arm a trial without the osboot files"
hatnicht "$OUT/ld4.after" "system: staged in slot B" "nothing staged"
esp_has osum-b.mb && bad "slot B left on the ESP" || ok "slot B removed again"
gleich "boot default unchanged" "$(conf_default)" ""
dienst_aus

fi

if want 22; then
echo "== 22. update UX: background download (fetch), size + progress, apply from the cache, separate restart; broken kernel rolls back =="
fresh_disk
dienst "$OUT/feed-good" && ok "feed up" || bad "feed does not start"
rc=$(lauf u1 "ota system fetch;cat /system/sys.stand;ota system status;exit")
hat "$OUT/u1.txt" "phase=downloaded" "fetch: phase downloaded"
hat "$OUT/u1.txt" "size=" "fetch: sys.stand carries the download size"
hatnicht "$OUT/u1.txt" "system: staged in slot B" "fetch stages nothing"
hat "$OUT/u1.txt" "system: no update pending" "fetch leaves no pending trial"
gleich "fetch: slot B hash == signed hash" "$(esp_sha osum-b.mb)" "$KSHA"
gleich "fetch: slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
[ "$(conf_default)" = "2" ] && bad "fetch armed slot B" || ok "fetch leaves default alone ('$(conf_default)')"
KREQ1=$(grep -aE "^20[06] " "$OUT/srv.log" | grep -ac "kernel-200")
[ "$KREQ1" -ge 1 ] && ok "fetch downloaded the kernel ($KREQ1 requests)" || bad "fetch never requested the kernel"
rc=$(lauf u2 "ota system apply;cat /system/sys.stand;ota system status;ota system restart;cat /gate-seed;exit" keep)
hat "$OUT/u2.txt" "system: staged in slot B" "apply stages from the pre-downloaded files"
hat "$OUT/u2.txt" "phase=staged" "sys.stand says staged (waits for the restart)"
SZ=$(tr -d '\r' < "$OUT/u2.txt" | sed -n 's/^size=//p' | tail -1)
DN=$(tr -d '\r' < "$OUT/u2.txt" | sed -n 's/^done=//p' | tail -1)
[ -n "$SZ" ] && [ "$SZ" = "$DN" ] && ok "progress: done == size ($DN of $SZ octets)" || bad "progress: done '$DN' size '$SZ'"
KREQ2=$(grep -aE "^20[06] " "$OUT/srv.log" | grep -ac "kernel-200")
gleich "apply did not download the kernel again" "$KREQ2" "$KREQ1"
hatnicht "$OUT/u2.txt" "$SEED" "ota system restart rebooted the machine (the line after it never ran)"
gleich "boot default is 2 after the staged apply" "$(conf_default)" "2"
rc=$(lauf u3 "ota system status;exit" keep)
gleich "after the restart the NEW kernel runs" "$(commit_of "$OUT/u3.txt")" "$NEW"
hat "$OUT/u3.txt" "system: pending trial of build" "trial boot is pending"
rc=$(lauf u4 "ota system confirm;cat /system/SYSVERSION;exit" keep)
hat "$OUT/u4.txt" "system: new kernel confirmed and promoted to slot A" "confirm promotes the new kernel"
hat "$OUT/u4.txt" "00000200" "SYSVERSION is 200"
dienst_aus
echo "-- 22b. counter-proof: service switched off downloads nothing"
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf u5 "ota set auto nein;ota service 1 system;cat /system/sys.stand;exit")
esp_has osum-b.mb && bad "auto=nein still downloaded slot B" || ok "auto=nein: nothing downloaded"
dienst_aus
echo "-- 22c. counter-proof: pre-downloaded but broken kernel -> 3 failed trials -> back on the old kernel"
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf q1 "cp /gate-seed /users/gate2.txt;ota system fetch;ota system apply;exit")
hat "$OUT/q1.txt" "system: staged in slot B" "staged from the cache"
dienst_aus
esp_get osboot.cfg > "$OUT/q.conf0"
python3 - "$OUT/q.conf0" "$OUT/q.conf" <<'EOF2'
import sys
lines = open(sys.argv[1], encoding="latin1").read().split("\n")
out, inb = [], False
for l in lines:
    if l.startswith("entry "):
        inb = "(update)" in l
    if inb and l.strip().startswith("cmdline "):
        l = l.replace(" initsh", " abpanic initsh", 1)
    out.append(l)
open(sys.argv[2], "w", encoding="latin1").write("\n".join(out))
EOF2
grep -qa abpanic "$OUT/q.conf" && ok "abpanic word on entry B" || bad "could not inject the fault"
esp_put "$OUT/q.conf" osboot.cfg
for b in 2 3 4; do
    ESP_KEEP=1 OTA_NETZ="$NETZ" OUT="$OUT" bash tools/install/oneshot.sh "q$b" platte "exit" 300 > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/q$b.txt" 2>/dev/null
done
hat "$OUT/q4.txt" "ab: TRIAL failed" "third attempt: trial declared failed"
gleich "ESP reads default 1 again" "$(conf_default)" "1"
rc=$(lauf q5 "cat /users/gate2.txt;ota system confirm;ota system status;cat /system/SYSVERSION;exit" keep)
gleich "after the rollback the OLD kernel runs" "$(commit_of "$OUT/q5.txt")" "$OLD"
hat "$OUT/q5.txt" "system: trial kernel was rolled back, update dropped" "update dropped"
hat "$OUT/q5.txt" "$SEED" "user file survived"
hat "$OUT/q5.txt" "00000100" "SYSVERSION unchanged (100)"
gleich "slot A is still the old kernel" "$(esp_sha osum.mb)" "$OLDSHA"
fi

if want 23; then
echo "== 23. boot partition space: slot B does not fit -> refused loudly before any kernel write; stale gz is cleared and the update fits =="
fresh_disk
dienst "$OUT/feed-good" && ok "feed up" || bad "feed does not start"
rc=$(lauf sp0 "ota system esp;exit")
FREE0=$(esp_free)
hat "$OUT/sp0.txt" "esp: free bytes $FREE0" "ota system esp reports the free bytes of the FAT (== mtools)"
KSIZE=$(stat -c%s "$OUT/img-new/osum.mb")
SPARE=$((6 * 1024 * 1024))
head -c $((FREE0 - SPARE)) /dev/urandom > "$OUT/filler.bin"
esp_put "$OUT/filler.bin" filler.bin
[ "$(esp_free)" -lt "$KSIZE" ] && ok "fixture: ESP free $(esp_free) < kernel $KSIZE" || bad "fixture: ESP still has room"
rc=$(lauf sp1 "ota system apply;ota system status;exit" keep)
hat "$OUT/sp1.txt" "ota: boot partition full: " "apply refuses with the space message"
hat "$OUT/sp1.txt" " MB free, " "message names the free space"
hat "$OUT/sp1.txt" " MB needed" "message names the needed space"
hatnicht "$OUT/sp1.txt" "system: staged" "nothing staged"
esp_has osum-b.mb && bad "slot B left on the ESP" || ok "no slot B on the ESP"
gleich "slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
gleich "boot default unchanged" "$(conf_default)" ""
mdel -i "$ESP" ::filler.bin
head -c "$FREE0" /dev/urandom > "$OUT/filler.bin"
esp_put "$OUT/filler.bin" filler.bin
gleich "fixture: ESP completely full" "$(esp_free)" "0"
rc=$(lauf sp1b "ota system apply;exit" keep)
hat "$OUT/sp1b.txt" "ota: boot partition full: 0 MB free, " "completely full ESP: refused with the space message"
hatnicht "$OUT/sp1b.txt" "system: staged" "completely full ESP: nothing staged"
esp_has osum-b.mb && bad "slot B left on the full ESP" || ok "no slot B on the full ESP"
mdel -i "$ESP" ::filler.bin
head -c $((FREE0 - SPARE)) /dev/urandom > "$OUT/filler.bin"
esp_put "$OUT/filler.bin" osum.mb.gz
esp_has osum.mb.gz && ok "fixture: stale osum.mb.gz fills the ESP" || bad "could not plant the stale gz"
rc=$(lauf sp2 "ota system apply restart;exit" keep)
hat "$OUT/sp2.txt" "system: staged in slot B" "apply stages slot B after clearing the stale gz"
esp_has osum.mb.gz && bad "stale osum.mb.gz survived" || ok "stale osum.mb.gz cleared"
gleich "slot B hash == signed hash" "$(esp_sha osum-b.mb)" "$KSHA"
gleich "slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
gleich "boot default is 2" "$(conf_default)" "2"
dienst_aus
fi

if want 24; then
echo "== 24. write lock: root is not the ESP disk (RAM root + SATA disk, like the Dell) -> apply unlocks the ESP disk for the update and locks it again =="
fresh_disk
dienst "$OUT/feed-good" && ok "feed up" || bad "feed does not start"
OSUM_EXTRA=sata OTA_NETZ="$NETZ" OUT="$OUT" bash tools/install/oneshot.sh wl0 iso "ls /dev/sda;mount /dev/sda1 /mnt vfat;echo probe > /mnt/PROBE.TXT;umount /mnt;exit" 400 > /dev/null 2>&1
sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/wl0.txt" 2>/dev/null
hat "$OUT/wl0.txt" "wlock: write denied dev=5" "counter-proof: a plain write to the ESP disk is denied while the root is the RAM disk"
esp_has PROBE.TXT && bad "counter-proof file reached the ESP" || ok "counter-proof file did not reach the ESP"
OSUM_EXTRA=sata OTA_NETZ="$NETZ" OUT="$OUT" bash tools/install/oneshot.sh wl1 iso "ls /dev/sda;ota system apply;cat /dev/wlock;exit" 600 > /dev/null 2>&1
sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/wl1.txt" 2>/dev/null
hat "$OUT/wl1.txt" "system: staged in slot B" "apply stages slot B although the root is not on the ESP disk"
hatnicht "$OUT/wl1.txt" "cannot create the kernel file" "no create failure"
hat "$OUT/wl1.txt" "wlock open=0 " "the ESP disk is locked again after the update"
gleich "slot B hash == signed hash" "$(esp_sha osum-b.mb)" "$KSHA"
gleich "slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
gleich "boot default is 2" "$(conf_default)" "2"
dienst_aus
fi

if want 25; then
echo "== 25. large overlay (like the Dell feed: 347 files + links): journal bigger than 8 KiB, apply log under /var/log =="
fresh_disk
rm -rf "$OUT/ovl-many"; mkdir -p "$OUT/ovl-many"
[ -f "$OUT/bin/echo" ] || bad "no built echo for the link target"
: > "$OUT/many.links"
for n in $(seq 1 380); do
    printf 'BIG-%04d\n' "$n" > "$OUT/ovl-many/gate-overlay-journal-limit-file-$(printf %04d "$n")"
done
for n in $(seq 1 20); do
    printf '/apps/gatemany%02d.osp/start /bin/gate-overlay-journal-limit-file-%04d\n' "$n" "$n" >> "$OUT/many.links"
done
pubt "$OUT/img-old" "$OUT/feed-many" dev --count 700 --overlay "$OUT/ovl-many" --links "$OUT/many.links" --gz && ok "big feed: build 700, 380 overlay files, 20 links" || { cat "$OUT/pub.log"; bad "publish big"; }
dienst "$OUT/feed-many" && ok "feed up" || bad "feed does not start"
rc=$(lauf b1 "ota system apply bg;sleep 150;cat /var/log/ota-apply.log;cat /bin/gate-overlay-journal-limit-file-0380;cat /bin/gate-overlay-journal-limit-file-0001;ls /apps/gatemany20.osp;cat /system/SYSVERSION;exit")
sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/b1.txt" 2>/dev/null
hatnicht "$OUT/b1.txt" "overlay install failed" "no overlay failure"
hatnicht "$OUT/b1.txt" "journal is full" "journal holds the whole list"
hat "$OUT/b1.txt" "BIG-0380" "last overlay file installed"
hat "$OUT/b1.txt" "BIG-0001" "first overlay file installed"
hat "$OUT/b1.txt" "start" "last syslink exists in its app folder"
hat "$OUT/b1.txt" "system: overlay committed" "apply log under /var/log/ota-apply.log is readable and complete"
hat "$OUT/b1.txt" "00000700" "SYSVERSION is 700"
dienst_aus
fi

if want 26; then
echo "== 26. non-root apply: an ordinary user cannot write the FAT boot partition -> refused up front with a clear message, nothing touched on the ESP =="
fresh_disk
dienst "$OUT/feed-good" && ok "feed up" || bad "feed does not start"
OSUM_EXTRA=sata OTA_NETZ="$NETZ" OUT="$OUT" bash tools/install/oneshot.sh nr1 iso "mkdir /etc;echo gate:x:1000:1000:gate:/:/bin/sh > /etc/passwd;su gate -c /bin/ota system apply;su gate -c /bin/ota system fetch;cat /dev/wlock;exit" 600 > /dev/null 2>&1
sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/nr1.txt" 2>/dev/null
hat "$OUT/nr1.txt" "needs root rights" "apply as an ordinary user: refused with the root-rights message"
hatnicht "$OUT/nr1.txt" "error 13" "no raw error 13"
hatnicht "$OUT/nr1.txt" "system: staged" "nothing staged"
hat "$OUT/nr1.txt" "wlock open=0 " "the ESP disk was never unlocked"
esp_has osum-b.mb && bad "slot B on the ESP after a refused apply" || ok "no slot B on the ESP"
rc=$(lauf nr2 "mkdir /etc;echo gate:x:1000:1000:gate:/:/bin/sh > /etc/passwd;su gate -c /bin/ota system apply;exit")
hat "$OUT/nr2.txt" "needs root rights" "installed disk (root on the ESP disk): apply as an ordinary user refused with the root-rights message"
hatnicht "$OUT/nr2.txt" "error 13" "installed disk: no raw error 13"
esp_has osum-b.mb && bad "slot B on the ESP after a refused apply (installed disk)" || ok "no slot B on the ESP (installed disk)"
gleich "slot A untouched" "$(esp_sha osum.mb)" "$OLDSHA"
dienst_aus
fi

if want 27; then
echo "== 27. system trial guard: unconfirmed trial kernel restarts by itself and falls back =="
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf w1 "ota set healthy 2;ota system apply;exit")
hat "$OUT/w1.txt" "system: staged in slot B" "(a) staged"
# no feed contact in the trial boot: sys.stand has to take build and commit from the pending note alone
dienst_aus
# Settings reads sys.stand: while the trial runs it must say `trial` (not `staged` = "restart required"),
# after the promote `current` with the commit filled in (Surface 8733: staged for ~4 min after the restart).
rc=$(lauf w2 "ota system status;ota set healthy 20;ota boot sh &;sleep 8;cat /system/sys.stand;sleep 30;echo STAND-AFTER;cat /system/sys.stand;ota system status;cat /system/SYSVERSION;exit" keep)
hat "$OUT/w2.txt" "phase=trial" "(a) sys.stand says trial while the new kernel is on probation"
hatnicht "$OUT/w2.txt" "phase=staged" "(a) sys.stand no longer asks for a restart during the trial"
sed -n '/STAND-AFTER/,$p' "$OUT/w2.txt" > "$OUT/w2.after"
hat "$OUT/w2.after" "phase=current" "(a) sys.stand says current after the promote"
grep -qaE 'commit=[0-9a-f]{7}' "$OUT/w2.after" && ok "(a) sys.stand carries the commit after the promote" || bad "(a) sys.stand commit empty after the promote"
gleich "(a) trial boot runs the NEW kernel" "$(commit_of "$OUT/w2.txt")" "$NEW"
hat "$OUT/w2.txt" "system: pending trial of build" "(a) before the health check the trial is pending"
hat "$OUT/w2.txt" "ota: start healthy, trial confirmed" "(a) ota boot (health check) confirms without ota confirm"
hat "$OUT/w2.txt" "system: new kernel confirmed and promoted to slot A" "(a) the health check promotes the kernel (HP 8108)"
hat "$OUT/w2.txt" "00000200" "(a) SYSVERSION 200 without ota confirm"
# Settings shows the failed program-update check with its reason (feed is down here)
rc=$(lauf w3 "ota search;cat /system/ota.stand;exit")
hat "$OUT/w3.txt" "phase=failed" "(a) app update check without a feed is recorded as failed"
hat "$OUT/w3.txt" "reason=ota: " "(a) ota.stand names why the app update check failed"
echo "-- 27b. trial kernel without health: nobody confirms, the boot only waits"
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf x1 "cp /gate-seed /users/gate3.txt;ota set guard 25;ota system apply;exit")
hat "$OUT/x1.txt" "system: staged in slot B" "(b) staged"
dienst_aus
for b in 2 3; do
    rc=$(lauf "x$b" "ota system status;sleep 150;cat /gate-seed;exit" keep)
    gleich "(b) trial boot $((b-1)) runs the NEW kernel" "$(commit_of "$OUT/x$b.txt")" "$NEW"
    hat "$OUT/x$b.txt" "system trial NOT confirmed in time" "(b) trial boot $((b-1)): the guard restarts the unconfirmed trial"
    hatnicht "$OUT/x$b.txt" "$SEED" "(b) trial boot $((b-1)): the unconfirmed kernel did not stay up"
done
hat "$OUT/x2.txt" "system: pending trial of build" "(b) status shows the pending trial"
# osboot's try counter allows two tries of slot B: the third boot already starts slot A
rc=$(lauf x4 "ota system status;exit" keep)
gleich "(b) third boot is back on the OLD kernel" "$(commit_of "$OUT/x4.txt")" "$OLD"
hat "$OUT/x4.txt" "ab: TRIAL failed" "(b) third boot: trial declared failed"
hat "$OUT/x4.txt" "system trial guard: nothing to do" "(b) the guard leaves the old kernel alone"
gleich "(b) ESP reads default 1 again" "$(conf_default)" "1"
rc=$(lauf x5 "cat /users/gate3.txt;ota system confirm;ota system status;cat /system/SYSVERSION;exit" keep)
gleich "(b) after the fallback the OLD kernel runs" "$(commit_of "$OUT/x5.txt")" "$OLD"
hat "$OUT/x5.txt" "system: trial kernel was rolled back, update dropped" "(b) update dropped"
hat "$OUT/x5.txt" "$SEED" "(b) user file survived"
hat "$OUT/x5.txt" "00000100" "(b) SYSVERSION unchanged (100)"
gleich "(b) slot A is still the old kernel" "$(esp_sha osum.mb)" "$OLDSHA"
echo "-- 27d. the update applied again after it was dropped boots as a trial and promotes (Surface 8825, 16.12.)"
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf x6 "ota system apply;exit" keep)
hat "$OUT/x6.txt" "system: staged in slot B" "(d) a dropped update can be applied again"
dienst_aus
gleich "(d) ESP reads default 2 again" "$(conf_default)" "2"
rc=$(lauf x7 "ota system status;ota system confirm;cat /system/SYSVERSION;exit" keep)
gleich "(d) the second trial boot runs the NEW kernel" "$(commit_of "$OUT/x7.txt")" "$NEW"
hat "$OUT/x7.txt" "system: new kernel confirmed and promoted to slot A" "(d) the second trial promotes"
hat "$OUT/x7.txt" "00000200" "(d) SYSVERSION 200"
echo "-- 27c. control: a confirmed trial is not restarted by the guard"
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf y1 "ota set guard 90;ota system apply;exit")
dienst_aus
rc=$(lauf y2 "ota system confirm;sleep 120;cat /gate-seed;exit" keep)
hat "$OUT/y2.txt" "system: new kernel confirmed and promoted to slot A" "(c) confirm promotes"
hat "$OUT/y2.txt" "$SEED" "(c) the confirmed boot stays up past the guard deadline"
hatnicht "$OUT/y2.txt" "system trial NOT confirmed in time" "(c) and the guard did not restart it"
fi

if want 28; then
echo "== 28. a restart that never tried the trial keeps the update; a counted failed try drops it =="
# `default 2` with a single entry makes osboot fall back to entry 1 without counting (cfg.fixup)
only_slot_a() {
    esp_get osboot.cfg > "$OUT/full.cfg"
    python3 -I - "$OUT/full.cfg" "$OUT/only-a.cfg" <<'PYEOF'
import sys
text = open(sys.argv[1], encoding="latin1").read().split("\nentry ")
open(sys.argv[2], "w", encoding="latin1").write("\nentry ".join(text[:2]))
PYEOF
    esp_put "$OUT/only-a.cfg" osboot.cfg
}
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf z1 "ota system apply;exit")
hat "$OUT/z1.txt" "system: staged in slot B" "staged"
dienst_aus
only_slot_a
# the apply of an older ota could not refresh the loader: the ESP still holds the pre-fix one
esp_put "$OUT/osboot-base.efi" EFI/BOOT/BOOTX64.EFI
BASE_SHA=$(sha256sum "$OUT/osboot-base.efi" | cut -d' ' -f1)
SHIPPED_SHA=$(sha256sum "$OUT/osboot-stand-in.efi" | cut -d' ' -f1)
gleich "fixture: the ESP loader is stale" "$(esp_sha EFI/BOOT/BOOTX64.EFI)" "$BASE_SHA"
gleich "fixture: the config still says default 2" "$(conf_default | head -1)" "2"
rc=$(lauf z2 "ota system confirm;ota system status;exit" keep)
gleich "not-tried boot keeps the installed loader" "$(esp_sha EFI/BOOT/BOOTX64.EFI)" "$BASE_SHA"
gleich "not-tried boot stages the shipped loader for probation" "$(esp_sha loader.nxt)" "$SHIPPED_SHA"
gleich "loader skipped the trial: the OLD kernel runs" "$(commit_of "$OUT/z2.txt")" "$OLD"
hat "$OUT/z2.txt" "not tried), update kept" "not-tried boot is reported"
hatnicht "$OUT/z2.txt" "update dropped" "not-tried boot does not drop the update"
hat "$OUT/z2.txt" "system: pending trial of build" "status still shows the pending trial"
esp_has osum-b.mb && ok "slot B still on the ESP" || bad "slot B removed"
esp_put "$OUT/full.cfg" osboot.cfg
rc=$(lauf z3 "ota system status;ota system confirm;cat /system/SYSVERSION;exit" keep)
gleich "next boot tries slot B: the NEW kernel runs" "$(commit_of "$OUT/z3.txt")" "$NEW"
hat "$OUT/z3.txt" "system: new kernel confirmed and promoted to slot A" "the kept update is promoted"
hat "$OUT/z3.txt" "00000200" "SYSVERSION 200"
hat "$OUT/z3.txt" "osboot: trying new loader 1" "that boot goes through the new loader"
gleich "the confirmed boot takes the new loader over" "$(esp_sha EFI/BOOT/BOOTX64.EFI)" "$SHIPPED_SHA"
echo "-- 28b. counter-proof: osboot counted a try, the old kernel runs anyway -> dropped"
fresh_disk
dienst "$OUT/feed-good" || bad "feed does not start"
rc=$(lauf z4 "ota system apply;exit")
dienst_aus
only_slot_a
printf '1\n' > "$OUT/try1"
esp_put "$OUT/try1" osboot.try
rc=$(lauf z5 "ota system confirm;ota system status;ota system restart;cat /var/log/ota.log;cat /var/log/ota-apply.log;exit" keep)
gleich "old kernel runs" "$(commit_of "$OUT/z5.txt")" "$OLD"
hat "$OUT/z5.txt" "system: trial kernel was rolled back, update dropped" "a counted try that left the old kernel running drops the update"
# Surface 8633 (14.12.): status kept showing "staged in slot B, restart to install" from the apply log
# after the rollback, and `ota system restart` ended with 1 and no word.
# confirm prints the verdict once; ota.log and the apply log (whose tail `ota system status` shows after a
# background apply; this foreground apply leaves no sys.apply, so status prints no tail here) carry it too
verdicts=$(grep -caF "system: trial kernel was rolled back, update dropped" "$OUT/z5.txt")
[ "$verdicts" -ge 3 ] && ok "rollback verdict in ota.log and the apply log ($verdicts)" \
    || bad "rollback verdict missing from ota.log or the apply log ($verdicts of 3)"
hat "$OUT/z5.txt" "system: no update pending, not restarting" "restart without a pending update says why"
hat "$OUT/z5.txt" "system: osboot counted trial boots 1" "the rollback logs how many tries osboot counted"
fi

if want 29; then
echo "== 29. Store apps are not touched by a system update: package settings (rev N+1) and image bundle explorer stay, viewer (no bundle) is laid as the fallback =="
bash tools/store/gen-storelist.sh --check && ok "lib/store/storelist.fi matches tools/store/preinstalled.txt" || bad "lib/store/storelist.fi is stale"
fresh_disk
rm -rf "$OUT/ovl-store"; mkdir -p "$OUT/ovl-store/apps/settings.osp" "$OUT/ovl-store/apps/explorer.osp" "$OUT/ovl-store/apps/viewer.osp" "$OUT/ovl-store/apps/calc.osp"
printf 'SYSTEM-PART-NEW\n' > "$OUT/ovl-store/gate-sysnew.txt"
for prog in settings explorer viewer calc; do
    { cat "$OUT/bin/echo"; printf 'STORE-IMAGE-OLD-%s\n' "$prog"; } > "$OUT/ovl-store/$prog"
done
printf 'version=1.0.0-IMAGE-OLD\n' > "$OUT/ovl-store/apps/settings.osp/INFO"
printf 'version=9.9.9-OTA-NEW\n' > "$OUT/ovl-store/apps/explorer.osp/INFO"
printf 'version=0.0.1-FALLBACK\n' > "$OUT/ovl-store/apps/viewer.osp/INFO"
printf 'version=1.0.0-CALC-IMAGE-NEW\n' > "$OUT/ovl-store/apps/calc.osp/INFO"
printf '/apps/settings.osp/start /bin/settings\n/apps/explorer.osp/start /bin/explorer\n/apps/viewer.osp/start /bin/viewer\n/apps/calc.osp/start /bin/calc\n' > "$OUT/store.links"
pubt "$OUT/img-new" "$OUT/feed-store" dev --count 700 --notes "$OUT/notes.txt" --overlay "$OUT/ovl-store" --links "$OUT/store.links" --gz \
    && ok "store feed: build 700, new kernel, 9 overlay files (4 bundle INFO + 4 /bin + 1 system part), 4 syslinks" || { cat "$OUT/pub.log"; bad "publish store feed"; }
# Device: settings = active Store package (rev N+1, own start), explorer = image bundle (SYSTEM marker), viewer = no bundle at all
rc=$(lauf t0 "mkdir /apps/settings.osp;echo version=3.0.0-STORE-PKG > /apps/settings.osp/INFO;cp /bin/echo /apps/settings.osp/start;chmod 755 /apps/settings.osp/start;mkdir /apps/explorer.osp;echo version=1.0.0-IMAGE > /apps/explorer.osp/INFO;echo x > /apps/explorer.osp/SYSTEM;mkdir /apps/calc.osp;echo x > /apps/calc.osp/SYSTEM;echo version=9.0.0-CALC-PKG > /apps/calc.osp/INFO;echo version=1.0.0-CALC-IMAGE-OLD > /apps/calc.osp/INFO.image;shasum /apps/settings.osp/start;cat /apps/settings.osp/INFO;cat /apps/explorer.osp/INFO;exit")
START_BEFORE=$(grep -aoE '^[0-9a-f]{64}' "$OUT/t0.txt" | head -1)
[ -n "$START_BEFORE" ] && ok "precondition: package start hash $START_BEFORE" || bad "no start hash before the update"
hat "$OUT/t0.txt" "version=3.0.0-STORE-PKG" "precondition: Store package settings is active"
dienst "$OUT/feed-store" && ok "feed up" || bad "feed does not start"
rc=$(lauf t1 "ota system search;ota system apply restart;exit")
hat "$OUT/t1.txt" "system: staged in slot B" "apply stages slot B (kernel exchange)"
rc=$(lauf t2 "cat /bin/gate-sysnew.txt;cat /apps/settings.osp/INFO;shasum /apps/settings.osp/start;shasum /bin/settings;cat /apps/explorer.osp/INFO;cat /apps/viewer.osp/INFO;cat /apps/calc.osp/INFO;cat /apps/calc.osp/INFO.image;ota system confirm;exit" keep)
gleich "the NEW kernel runs the trial" "$(commit_of "$OUT/t2.txt")" "$NEW"
hat "$OUT/t2.txt" "SYSTEM-PART-NEW" "the system part of the update is there"
hat "$OUT/t2.txt" "version=3.0.0-STORE-PKG" "Store package settings: version unchanged"
hatnicht "$OUT/t2.txt" "IMAGE-OLD" "Store package settings: the older image INFO did not overwrite it"
hat "$OUT/t2.txt" "$START_BEFORE" "Store package settings: start file byte-identical"
hatnicht "$OUT/t2.txt" "$(sha256sum "$OUT/ovl-store/settings" | cut -d' ' -f1)" "no new /bin/settings of the image was laid"
hat "$OUT/t2.txt" "version=9.9.9-OTA-NEW" "image bundle explorer without package: the update renews it"
hat "$OUT/t2.txt" "version=9.0.0-CALC-PKG" "superseded bundle calc: the package stays in front"
hat "$OUT/t2.txt" "version=1.0.0-CALC-IMAGE-NEW" "superseded bundle calc: the parked image copy is renewed"
hat "$OUT/t2.txt" "version=0.0.1-FALLBACK" "fallback: viewer had no bundle, the update laid the image INFO"
hat "$OUT/t2.txt" "system: new kernel confirmed and promoted to slot A" "confirm promotes the new kernel"
rc=$(lauf t3 "cat /apps/settings.osp/INFO;shasum /apps/settings.osp/start;cat /apps/explorer.osp/INFO;ota system search;exit" keep)
gleich "next boot (slot A) runs the new kernel" "$(commit_of "$OUT/t3.txt")" "$NEW"
hat "$OUT/t3.txt" "version=3.0.0-STORE-PKG" "after the reboot: package settings still active"
hat "$OUT/t3.txt" "$START_BEFORE" "after the reboot: package start still byte-identical"
hat "$OUT/t3.txt" "version=9.9.9-OTA-NEW" "after the reboot: image bundle explorer stays renewed"
hat "$OUT/t3.txt" "system: up to date" "search says up to date"
dienst_aus

echo "-- 29b. sysapp lines for Store apps are refused by the device"
mkfeed "$OUT/feed-storeapp"
puba "$OUT/feed-storeapp" settings "$OUT/app-good" 1 --probe && ok "sysapp settings rev 1 published (a mistake the device must ignore)" || bad "publish sysapp settings"
puba "$OUT/feed-storeapp" gateapp "$OUT/app-good" 1 --probe && ok "sysapp gateapp rev 1 published (control: not a Store app)" || bad "publish sysapp gateapp"
dienst "$OUT/feed-storeapp" && ok "feed up" || bad "feed does not start"
rc=$(lauf t4 "mkdir /apps/settings.osp;echo version=3.0.0-STORE-PKG > /apps/settings.osp/INFO;ota system apply;gateapp CONTROL-RUNS;shasum /bin/settings;cat /system/apps.rev;exit")
sed -n '/^osum\$ ota system apply/,$p' "$OUT/t4.txt" > "$OUT/t4.after"
hat "$OUT/t4.after" "ota: app is updated by the Store, skipped: settings" "sysapp settings is named and skipped"
line_has "$OUT/t4.after" "CONTROL-RUNS" "control: the non-Store sysapp was installed"
hatnicht "$OUT/t4.after" "settings 1" "no revision recorded for the Store app"
dienst_aus

fi

if want 30; then
    . tools/osupdate/sec_keyrotate.sh
fi

if want 31; then
echo "== 31. driver packages are renewed with the system (drivers.part.sh) =="
. tools/osupdate/drivers.part.sh
fi

echo
echo "osupdate: $pass/$fail OK/FAIL"
[ "$fail" = 0 ]
