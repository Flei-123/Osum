# shellcheck shell=bash
# Section 31 of run.sh: driver packages travel with the system stand (sourced, uses run.sh helpers).
# The image has edudemo version 1 installed; the stand carries edudemo version 2 and a package
# this device does not have. A renewed package is never put over the installed one: it waits in
# .next-<name> for its trial start (the trial itself: tools/drvstore/trial.part.sh).

DRV_LOOK="echo ==LIVE;cat /lib/drivers/edudemo/driver.inf;echo ==NEXT;cat /lib/drivers/.next-edudemo/driver.inf;echo ==END"

drv_apply_confirm() { # <name> <feed>: apply with restart, trial boot, confirm
    dienst "$2" && ok "$1: feed up" || bad "$1: feed does not start"
    lauf "${1}a" "ota system search;ota system apply restart;exit" > /dev/null
    lauf "${1}b" "cat /system/SYSOVL;$DRV_LOOK;exit" keep > /dev/null
    lauf "${1}c" "ota system confirm;$DRV_LOOK;ls /lib/drivers;exit" keep > /dev/null
    gleich "$1: trial boot runs the new kernel" "$(commit_of "$OUT/${1}b.txt")" "$NEW"
}
# drv_waits <log> <what>: installed version 1 untouched, version 2 beside it
drv_waits() {
    awk '/==LIVE/{f=1;next} /==NEXT/{f=0} f' "$1" > "$1.live"
    awk '/==NEXT/{f=1;next} /==END/{f=0} f' "$1" > "$1.next"
    line_has "$1.live" "version=1" "$2: the installed driver is not overwritten"
    line_has "$1.next" "version=2" "$2: the new one waits for its trial start"
}

feed_drv="$OUT/feed-drv"
pubt "$OUT/img-new" "$feed_drv" dev --count 200 --drivers "$OUT/drv-new" --gz \
    && ok "stand 200 with driver packages published" || { cat "$OUT/pub.log"; bad "publish drivers"; }
grep -qa "^sysfile.driverpkg.*/lib/drivers/edudemo/driver.inf.edudemo" "$feed_drv/system/dev/VERZEICHNIS" \
    && ok "signed list carries the package lines" || bad "no package lines in the list"
# A client from before the trial start swaps every `driver` line in place: no package member may be one.
grep -qaE "^sysfile.driver[^p].*/lib/drivers/" "$feed_drv/system/dev/VERZEICHNIS" \
    && bad "a package member is listed as a plain driver file" || ok "older clients see no package member to overwrite"
cp -a "$feed_drv" "$OUT/feed-drv-broken"
rm -f "$OUT"/feed-drv-broken/system/dev/f200-d*-edudemo.omod*

echo "-- counter-proof: the same update without driver packages leaves the old one --"
fresh_disk
drv_apply_confirm d1 "$OUT/feed-good"
line_has "$OUT/d1c.txt" "version=1" "counter-proof: stale package stays at version 1"
hatnicht "$OUT/d1c.txt" "version=2" "counter-proof: nothing waits"

# That is the state an older client leaves behind: stand 200 installed, its drivers not.
echo "-- same stand, stale driver package: reported, staged by the periodic check, only once --"
dienst "$feed_drv" && ok "d1r: feed up" || bad "d1r: feed does not start"
lauf d1s "ota system search;$DRV_LOOK;exit" keep > /dev/null
hat "$OUT/d1s.txt" "driver files that do not match this stand" "search reports the mismatch"
hatnicht "$OUT/d1s.txt" "version=2" "search changes nothing"
lauf d1r "ota set auto ja;ota service 1 system;$DRV_LOOK;ls /lib/drivers;exit" keep > /dev/null
hat "$OUT/d1r.txt" "driver waits for its trial start: edudemo" "the periodic check stages the driver itself"
hat "$OUT/d1r.txt" "drivers renewed, restart to load them" "and asks for a restart"
drv_waits "$OUT/d1r.txt" "repair"
hatnicht "$OUT/d1r.txt" "otherpkg" "repair installs no new package"
lauf d1n "ota system apply;exit" keep > /dev/null
hat "$OUT/d1n.txt" "drvstore: pkg edudemo ok" "the kernel accepts the waiting package on boot"
hatnicht "$OUT/d1n.txt" "driver files that do not match" "a waiting package is not fetched again"

echo "-- a driver file cannot be fetched: nothing changes --"
fresh_disk
dienst "$OUT/feed-drv-broken" && ok "feed up" || bad "feed does not start"
lauf d2 "ota system search;ota system apply;$DRV_LOOK;exit" > /dev/null
hat "$OUT/d2.txt" "ota: driver download or check failed" "missing driver file refuses the update"
line_has "$OUT/d2.txt" "version=1" "the old driver package is still there"
hatnicht "$OUT/d2.txt" "version=2" "and nothing half staged waits"
esp_has osum-b.mb && bad "slot B written" || ok "no new kernel without its driver"

echo "-- real update old -> new --"
fresh_disk
drv_apply_confirm d3 "$feed_drv"
drv_waits "$OUT/d3b.txt" "trial boot"
hatnicht "$OUT/d3b.txt" "1/lib/drivers/edudemo/driver.inf" "the package is not part of the overlay journal"
drv_waits "$OUT/d3c.txt" "after confirm"
hatnicht "$OUT/d3c.txt" "otherpkg" "a package the device never had is not installed"
dienst_aus
