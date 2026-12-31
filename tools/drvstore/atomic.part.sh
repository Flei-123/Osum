# SPDX-License-Identifier: GPL-2.0-only
# Sourced by run.sh (uses its helpers: ok/bad/has/hasnot, mkimg, runvm, $D, $MK).
# Atomic install, refusal of invalid packages, boot fallback to the previous package, /proc/drivers reasons.
AT="$D/at"
mkat() {
    local variant=$1; shift
    python3 tools/drvstore/mkpkg.py build "$AT/$variant" --module "$MK" --name swapme --match "pci 1234:11e8" --rights mmio "$@" > /dev/null
}
mkat v1 --version 1 --rank 50
mkat v2 --version 2 --rank 50
mkat garbage --version 3 --rank 50 --garbage
mkat wrongabi --version 3 --rank 50 --abi 2
mkat nomod --version 3 --rank 50 --no-module
mkat badsig --version 3 --rank 50 --bad-sig
mkat tamper --version 3 --rank 50 --tamper
# signed, but only the kernel's manifest parser rejects it (rank above 255): proves the install asks the kernel
python3 -I - "$AT" <<'PY'
import os, shutil, sys
sys.path.insert(0, "tools/module")
from mkomod import ed25519_sign
import signkey
dst = sys.argv[1] + "/rank/swapme"
shutil.copytree(sys.argv[1] + "/v1/swapme", dst)
data = open(dst + "/driver.inf", "rb").read().replace(b"rank=50", b"rank=300")
open(dst + "/driver.inf", "wb").write(data)
open(dst + "/driver.inf.sig", "wb").write(ed25519_sign(signkey.read_seed(signkey.default_seed_path()), data))
PY
# image member list for one package variant, placed at <dest> in the guest
atfiles() {
    local variant=$1 dest=$2 f
    printf '%s ' "$dest/"
    for f in $(ls "$AT/$variant/swapme"); do printf '%s ' "$dest/$f=$AT/$variant/swapme/$f"; done
}
ATSRC="/t/at/"
for v in v2 garbage wrongabi nomod badsig tamper rank; do ATSRC="$ATSRC $(atfiles $v /t/at/$v)"; done
cat > "$D/a1.sh" <<'EOS'
echo ==A1==
drvctl install /t/at/garbage
drvctl install /t/at/wrongabi
drvctl install /t/at/nomod
drvctl install /t/at/badsig
drvctl install /t/at/tamper
drvctl install /t/at/rank
echo ==KEPT==
cat /lib/drivers/swapme/driver.inf
echo ==NOSTAGE==
cat /lib/drivers/.new-swapme/driver.inf
echo ==NOPREV==
cat /lib/drivers/.prev-swapme/driver.inf
echo ==GOOD==
drvctl install /t/at/v2
cat /lib/drivers/swapme/driver.inf
echo ==WAITS==
cat /lib/drivers/.next-swapme/driver.inf
echo ==A1END==
EOS
cat > "$D/a2.sh" <<'EOS'
echo ==A2==
cat /proc/drivers
echo ==A2END==
EOS
cat > "$D/a3.sh" <<'EOS'
drvctl ask
echo ==A3==
cat /lib/drivers/swapme/driver.inf
echo ==PREV==
cat /lib/drivers/.prev-swapme/driver.inf
echo ==A3END==
EOS
mkimg atom1 $(atfiles v1 /lib/drivers/swapme) $ATSRC "/t/a1.sh=$D/a1.sh" "/t/a2.sh=$D/a2.sh" "/t/a3.sh=$D/a3.sh" /etc/
SCRIPT=/t/a1.sh runvm atom1 "" -device edu
cp "$D/d-atom1.img" "$D/d-atom2.img"
SCRIPT=/t/a2.sh runvm atom2 "" -device edu
cp "$D/d-atom2.img" "$D/d-atom3.img"
SCRIPT=/t/a3.sh runvm atom3 "" -device edu
A1="$D/atom1.klar"
for bad_pkg in garbage wrongabi nomod; do
    has "$A1" "drvctl: package is not valid, refused: /t/at/$bad_pkg" "atomic install: $bad_pkg package refused with the boot-time rules"
done
has "$A1" "drvctl: signature check failed for /t/at/badsig" "atomic install: bad signature refused"
has "$A1" "drvctl: staged copy failed verification, kept: swapme" "atomic install: manifest only the kernel parser rejects is refused after staging"
has "$A1" "drvstore: ctl verify swapme 6" "atomic install: kernel verdict for the bad manifest is E_NUM (6)"
has "$A1" "drvstore: ctl verify swapme 0" "atomic install: kernel accepted the good staged copy"
has "$A1" "drvctl: signature check failed for /t/at/tamper" "atomic install: tampered manifest refused"
awk '/==A1==/{f=1} /==KEPT==/{f=0} f' "$A1" > "$D/a1.refused"
hasnot "$D/a1.refused" "installed " "counter-proof atomic install: no refused package reported as installed"
awk '/==KEPT==/{f=1} /==NOSTAGE==/{f=0} f' "$A1" > "$D/a1.kept"
has "$D/a1.kept" "version=1" "atomic install: installed package untouched after refusals"
awk '/==NOSTAGE==/{f=1} /==NOPREV==/{f=0} f' "$A1" > "$D/a1.stage"
hasnot "$D/a1.stage" "name=swapme" "atomic install: no staging dir left behind"
awk '/==NOPREV==/{f=1} /==GOOD==/{f=0} f' "$A1" > "$D/a1.noprev"
hasnot "$D/a1.noprev" "name=swapme" "atomic install: refusals leave no backup dir"
awk '/==GOOD==/{f=1} /==WAITS==/{f=0} f' "$A1" > "$D/a1.good"
has "$D/a1.good" "installed swapme (active after reboot)" "atomic install: valid package installed"
has "$D/a1.good" "version=1" "atomic install: the installed package is not overwritten"
awk '/==WAITS==/{f=1} /==A1END==/{f=0} f' "$A1" > "$D/a1.waits"
has "$D/a1.waits" "version=2" "atomic install: the new version waits for its trial start"
awk '/==A3==/{f=1} /==PREV==/{f=0} f' "$D/atom3.klar" > "$D/a3.live"
has "$D/a3.live" "version=2" "atomic install: the proven version replaced the old one"
awk '/==PREV==/{f=1} /==A3END==/{f=0} f' "$D/atom3.klar" > "$D/a3.prev"
has "$D/a3.prev" "version=1" "atomic install: replaced package kept as .prev-swapme"
has "$D/atom2.klar" "drvstore: pkg swapme ok" "atomic install reboot: new package valid at boot"
hasnot "$D/atom2.klar" "falling back to previous package" "atomic install reboot: no fallback for a valid package"
hasnot "$D/atom2.klar" "pkg swapme rejected" "atomic install reboot: /proc/drivers lists no problem package"
has "$D/atom2.klar" "drv=swapme src=store bind=bound" "atomic install reboot: device bound to the new package"
# boot fallback: installed package broken (tampered manifest), previous one intact
mkimg fb1 $(atfiles tamper /lib/drivers/swapme) $(atfiles v1 /lib/drivers/.prev-swapme)
mkimg fb3 $(atfiles tamper /lib/drivers/swapme) $(atfiles badsig /lib/drivers/.prev-swapme)
mkimg fb2 $(atfiles tamper /lib/drivers/swapme)
runvm fb1 "" -device edu &
runvm fb2 "" -device edu &
runvm fb3 "" -device edu &
wait
has "$D/fb1.klar" "drvstore: falling back to previous package swapme" "fallback: boot log says it falls back"
has "$D/fb1.klar" "drvstore: pkg swapme ok fallback" "fallback: previous package accepted"
has "$D/fb1.klar" "drv=swapme src=store bind=bound" "fallback: device bound to the previous package"
has "$D/fb1.klar" "pkg swapme fallback-to-previous 20 bad-signature" "fallback: /proc/drivers shows why the installed package was refused"
for n in fb2 fb3; do
    has "$D/$n.klar" "drvstore: pkg swapme rejected 20" "counter-proof fallback $n: nothing valid to fall back to, package rejected"
    has "$D/$n.klar" "pkg swapme rejected 20 bad-signature" "counter-proof fallback $n: /proc/drivers shows the rejection reason"
    hasnot "$D/$n.klar" "falling back to previous package" "counter-proof fallback $n: no fallback"
    hasnot "$D/$n.klar" "drv=swapme" "counter-proof fallback $n: no driver bound"
done
