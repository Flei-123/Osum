# shellcheck shell=bash
# Section 31 of run.sh: driver packages travel with the system stand (sourced, uses run.sh helpers).
# The image has edudemo version 1 installed; the stand carries edudemo version 2 and a package
# this device does not have.

drv_apply_confirm() { # <name> <feed>: apply with restart, trial boot, confirm
    dienst "$2" && ok "$1: feed up" || bad "$1: feed does not start"
    lauf "${1}a" "ota system search;ota system apply restart;exit" > /dev/null
    lauf "${1}b" "cat /system/SYSOVL;cat /lib/drivers/edudemo/driver.inf;exit" keep > /dev/null
    lauf "${1}c" "ota system confirm;cat /lib/drivers/edudemo/driver.inf;ls /lib/drivers;exit" keep > /dev/null
    gleich "$1: trial boot runs the new kernel" "$(commit_of "$OUT/${1}b.txt")" "$NEW"
}

feed_drv="$OUT/feed-drv"
pubt "$OUT/img-new" "$feed_drv" dev --count 200 --drivers "$OUT/drv-new" --gz \
    && ok "stand 200 with driver packages published" || { cat "$OUT/pub.log"; bad "publish drivers"; }
grep -qa "^sysfile.driver.*/lib/drivers/edudemo/driver.inf.edudemo" "$feed_drv/system/dev/VERZEICHNIS" \
    && ok "signed list carries the driver lines" || bad "no driver lines in the list"
cp -a "$feed_drv" "$OUT/feed-drv-broken"
rm -f "$OUT"/feed-drv-broken/system/dev/f200-d*-edudemo.omod*

echo "-- counter-proof: the same update without driver packages leaves the old one --"
fresh_disk
drv_apply_confirm d1 "$OUT/feed-good"
line_has "$OUT/d1c.txt" "version=1" "counter-proof: stale package stays at version 1"

# That is the state an older client leaves behind: stand 200 installed, its drivers not.
echo "-- same stand, stale driver package: reported, renewed by the periodic check, only once --"
dienst "$feed_drv" && ok "d1r: feed up" || bad "d1r: feed does not start"
lauf d1s "ota system search;cat /lib/drivers/edudemo/driver.inf;exit" keep > /dev/null
hat "$OUT/d1s.txt" "driver files that do not match this stand" "search reports the mismatch"
line_has "$OUT/d1s.txt" "version=1" "search changes nothing"
lauf d1r "ota set auto ja;ota service 1 system;cat /lib/drivers/edudemo/driver.inf;ls /lib/drivers;exit" keep > /dev/null
hat "$OUT/d1r.txt" "drivers renewed, restart to load them" "the periodic check renews the drivers itself"
line_has "$OUT/d1r.txt" "version=2" "the installed package now matches the stand"
hatnicht "$OUT/d1r.txt" "otherpkg" "repair installs no new package"
lauf d1n "ota system apply;exit" keep > /dev/null
hat "$OUT/d1n.txt" "drvstore: pkg edudemo ok" "the kernel accepts the renewed package on boot"
hatnicht "$OUT/d1n.txt" "driver files that do not match" "nothing left to renew"

echo "-- a driver file cannot be fetched: nothing changes --"
fresh_disk
dienst "$OUT/feed-drv-broken" && ok "feed up" || bad "feed does not start"
lauf d2 "ota system search;ota system apply;cat /lib/drivers/edudemo/driver.inf;exit" > /dev/null
hat "$OUT/d2.txt" "ota: overlay file download or check failed" "missing driver file refuses the update"
line_has "$OUT/d2.txt" "version=1" "the old driver package is still there"
esp_has osum-b.mb && bad "slot B written" || ok "no new kernel without its driver"

echo "-- real update old -> new --"
fresh_disk
drv_apply_confirm d3 "$feed_drv"
line_has "$OUT/d3b.txt" "version=2" "trial boot: the installed package is renewed with the kernel"
hat "$OUT/d3b.txt" "1/lib/drivers/edudemo/driver.inf" "the old package is in the rollback journal"
hat "$OUT/d3b.txt" "drvstore: pkg edudemo ok" "the new kernel accepts the renewed package"
line_has "$OUT/d3c.txt" "version=2" "after confirm the renewed package stays"
hatnicht "$OUT/d3c.txt" "otherpkg" "a package the device never had is not installed"
dienst_aus
