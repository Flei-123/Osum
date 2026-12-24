# Sourced by run.sh: bind=manual (kernel/bus/drvinf.fi). A manual package binds by name only, never on its own. Tier
# compat, so that the late bind of drvlate, which the compat display drivers take, is covered too.
mpkg() { python3 tools/drvstore/mkpkg.py build "$D/pkman" --module "$MK" --tier compat --match "pci 1234:11e8" --rights mmio "$@" > /dev/null; }
mpkg --name manualdemo --bind manual
mpkg --name autodemo
printf 'tiers=native+compat\n' > "$D/conf-compat"
printf '%s\n' "sleep 3" "echo ==BOOT==" "drvctl list" "cat /proc/drivers" "echo ==LOAD==" "drvctl load manualdemo" \
    "cat /proc/drivers" "echo ==END==" > "$D/m.sh"
for p in manualdemo autodemo; do
    PKOUT=""
    addpk /lib/drivers "$D/pkman" "$p"
    mkimg "m-$p" $PKOUT "/etc/drvstore.conf=$D/conf-compat" "/t/m.sh=$D/m.sh"
    SCRIPT=/t/m.sh runvm "m-$p" "" -device edu &
done
wait
M="$D/m-manualdemo.klar"
awk '/==LOAD==/{exit} {print}' "$M" > "$D/m.before"
awk '/==LOAD==/{f=1} f' "$M" > "$D/m.after"
has "$M" "==END==" "manual: script ran to the end"
has "$M" "drvstore: pkg manualdemo ok manual" "manual: the boot report names the package manual"
hasnot "$D/m.before" "drvstore: bind manualdemo -> " "manual: not bound at boot"
hasnot "$D/m.before" "edudemo: ven=" "manual: the module never ran at boot"
has "$D/m.before" "pkg manualdemo version=1 rank=10 sig=ok manual tier=compat" "manual: drvctl list marks it"
has "$D/m.after" "load manualdemo ok bound=1" "manual: drvctl load binds it"
has "$D/m.after" "drv=manualdemo src=store bind=bound" "manual: bound after the command"
has "$D/m-autodemo.klar" "drvstore: bind autodemo -> " "counter-proof manual: the same compat package without the key binds at boot"
hasnot "$M" "EXCEPTION" "manual: no kernel exception"
