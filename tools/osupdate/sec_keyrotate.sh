# SPDX-License-Identifier: GPL-2.0-only
# Section 30 of tools/osupdate/run.sh (sourced; needs section 1 of it).
# The "old device" runs a kernel that trusts only the pre-rotation keys and carries two driver packages
# signed with the old development key. One real update brings the release kernel and, in the same
# trial-protected update (--drivers), the re-signed copy of ONE of them; the other one is the control that the old
# key is dead afterwards. A device with a rolled back trial would get its old packages back with the old kernel.

echo "== 30. module key rotation through a real update =="
K30="$OUT/keyrot"
mkdir -p "$K30"
OLDSEED=$(python3 tools/module/signkey.py seed dev)
NEWSEED=$(python3 tools/module/signkey.py seed release)
python3 tools/module/signkey.py pub "$OLDSEED" > "$K30/keys.old"

bash tools/build-kernel.sh "$K30/old.mb" --stufe 0 --key-profile transition --module-keys "$K30/keys.old" > "$K30/old.log" 2>&1 \
    && ok "old kernel: trusts the old key only" || { tail -5 "$K30/old.log"; bad "old kernel build"; }
bash tools/build-kernel.sh "$K30/new.mb" --stufe 0 --key-profile release > "$K30/new.log" 2>&1 \
    && ok "new kernel: release key profile" || { tail -5 "$K30/new.log"; bad "release kernel build"; }
# the installer of the test image must see another version string after the update
mkdir -p "$K30/img"
bash tools/kernel/recommit.sh "$K30/new.mb.elf" "$NEW" "$K30/img/osum.mb" > /dev/null \
    && ok "release kernel prepared (commit $NEW)" || bad "recommit of the release kernel"

# the image of section 1 has both packages installed, signed with the old key: the update delivers
# edudemo again, olddemo is nobody's concern
mkdir -p "$K30/pk"
cp -a "$OUT/drv-old/edudemo" "$OUT/drv-old/olddemo" "$K30/pk/"

python3 tools/module/resign.py "$K30/resigned" "$K30/pk/edudemo" --seed "$NEWSEED" > "$K30/resign.log" 2>&1 \
    && ok "package re-signed with the release key" || { cat "$K30/resign.log"; bad "resign.py"; }
cp "$K30/pk/edudemo/driver.inf.sig" "$K30/sig.keep"
printf 'X' | dd of="$K30/pk/edudemo/driver.inf.sig" bs=1 count=1 conv=notrunc status=none
python3 tools/module/resign.py "$K30/tampered" "$K30/pk/edudemo" --seed "$NEWSEED" > "$K30/tamper.log" 2>&1 \
    && bad "resign.py blessed a tampered package" || ok "counter-proof: resign.py refuses a tampered package"
cp "$K30/sig.keep" "$K30/pk/edudemo/driver.inf.sig"

MODULE_KEYS=tools/module/keys.release pubt "$K30/img" "$K30/feed" dev --count 200 --drivers "$K30/resigned" --gz \
    && ok "update published: release kernel + re-signed package" || { cat "$OUT/pub.log"; bad "publish keyrot"; }

# the old device: basis disk with the old kernel in slot A
fresh_disk
esp_put "$K30/old.mb" osum.mb

export OSUM_QEMU_EXTRA="-device edu"
dienst "$K30/feed" || bad "feed does not start"
lauf k1 "cat /proc/drivers;ota system apply;exit" > /dev/null
hat "$OUT/k1.txt" "drvstore: pkg edudemo ok" "before: the old device accepts the old key"
hat "$OUT/k1.txt" "drvstore: pkg olddemo ok" "before: also the second package"
hat "$OUT/k1.txt" "system: staged in slot B" "the old device accepts the update"
lauf k2 "cat /proc/drivers;ota system confirm;exit" keep > /dev/null
gleich "trial boot runs the release kernel" "$(commit_of "$OUT/k2.txt")" "$NEW"
hat "$OUT/k2.txt" "system: new kernel confirmed and promoted to slot A" "confirmed"
lauf k3 "cat /proc/drivers;exit" keep > /dev/null
hat "$OUT/k3.txt" "drvstore: pkg edudemo ok" "after: the re-signed package is accepted"
hat "$OUT/k3.txt" "drv=edudemo src=store bind=bound" "after: the re-signed module loads and binds"
hat "$OUT/k3.txt" "drvstore: pkg olddemo rejected" "after: the old key is not trusted any more"
hatnicht "$OUT/k3.txt" "drvstore: pkg olddemo ok" "counter-proof: the old package is not accepted"
unset OSUM_QEMU_EXTRA
dienst_aus
