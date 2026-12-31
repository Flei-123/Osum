# Sourced by run.sh: the boot-loop protection (kernel/bus/drvguard.fi). Every boot of one image is the
# same disk again; "pulling the plug" = killing QEMU without any orderly shutdown of the guest.
bash tools/module/build.sh "$D/hangdemo.omod" --source module/store/hangdemo.fi --libdir module/store/testlib > "$D/mh.txt" 2>&1 && ok "hangdemo module builds and is signed" || { bad "hangdemo module"; tail -5 "$D/mh.txt"; }

GUARD_EDU="-device pci-testdev -device edu"
HUNG="hangdemo: hanging"

gpkg() {
    local set=$1 module=$2; shift 2
    mkdir -p "$D/$set"
    python3 tools/drvstore/mkpkg.py build "$D/$set" --module "$D/$module.omod" "$@" > /dev/null
}
gscript() { printf '%s\n' "${@:2}" > "$D/g-$1.sh"; }
gscript list "echo ==G==" "cat /proc/drivers" "drvctl list" "echo ==END=="
gscript retry "echo ==G==" "drvctl retry hangdemo" "drvctl retry edudemo" "echo ==END=="
gscript unlock "echo ==G==" "drvctl load edudemo" "drvctl retry edudemo" "cat /proc/drivers" "echo ==END=="
gscript up "echo ==UP==" "sleep 300"
gscript settle "echo ==UP==" "sleep 45" "echo ==SETTLED==" "sleep 300"
gscript loose "echo ==G==" "drvctl retry auxdemo" "echo ==END=="

# image name, then package sets or mkfs entries; every guest script is on board
gimg() {
    local img=$1 files="" a p f; shift
    for a in "$@"; do
        case $a in
            /*) files="$files $a" ;;
            *) for p in $(ls "$D/$a"); do
                   files="$files /lib/drivers/$p/"
                   for f in $(ls "$D/$a/$p"); do files="$files /lib/drivers/$p/$f=$D/$a/$p/$f"; done
               done ;;
        esac
    done
    for f in list retry unlock up settle loose; do files="$files /t/g-$f.sh=$D/g-$f.sh"; done
    mkimg "$img" $files
}
# one boot of the disk of image $1 as run $2 with guest script $3, to the orderly shutdown at its end
gboot() {
    cp "$D/d-$1.img" "$D/d-$2.img"
    SCRIPT="/t/g-$3.sh" runvm "$2" "" $GUARD_EDU
    cp "$D/d-$2.img" "$D/d-$1.img"
}
# like gboot, but pull the plug as soon as the serial log shows $4
gkill() {
    cp "$D/d-$1.img" "$D/d-$2.img"
    : > "$D/o-$2.txt"
    SCRIPT="/t/g-$3.sh" vm "$2" "" $GUARD_EDU &
    local pid=$!
    while kill -0 $pid 2>/dev/null && ! grep -qaF -- "$4" "$D/o-$2.txt"; do sleep 0.2; done
    kill $pid 2>/dev/null
    wait $pid 2>/dev/null
    cp "$D/d-$2.img" "$D/d-$1.img"
    tr -cd '\11\12\15\40-\176' < "$D/o-$2.txt" > "$D/$2.klar"
}

# ratchet: no second way to run driver code from disk past the guard (bootmods.fi is the loader's own test,
# behind an explicit boot word, not a package)
loaders=$(grep -rla 'module\.load(' kernel --include=*.fi | grep -v '^kernel/ldr/' | sort | tr '\n' ' ')
[ "$loaders" = "kernel/bus/drvloose.fi kernel/bus/drvstore.fi kernel/init/bootmods.fi " ] && ok "guard: no new module load path" || bad "guard: new module load path, route it through drvguard: $loaders"
calls="$(grep -ac 'module\.load(' kernel/bus/drvstore.fi) $(grep -ac 'module\.load(' kernel/bus/drvloose.fi) $(grep -ac 'bind_run(' kernel/bus/drvstore.fi)"
[ "$calls" = "2 1 2" ] && ok "guard: loads sit behind bind_pci and drvloose only" || bad "guard: load/bind call sites changed ($calls, expected 2 1 2)"

# 1) a driver that hangs inside the bind, next to a healthy one that returned moments before
gpkg gset-hang edudemo --name edudemo --match "pci 1b36:0005" --rights mmio
gpkg gset-hang edudemo --name lowrank --match "pci 1234:11e8" --rank 1 --rights mmio
gpkg gset-hang hangdemo --name hangdemo --match "pci 1234:11e8" --rank 50
gimg ghang gset-hang
cp "$D/d-ghang.img" "$D/d-gmutant.img"
gkill ghang h1 list "$HUNG"
has "$D/h1.klar" "$HUNG" "guard: first boot binds the hanging driver"
has "$D/h1.klar" "drvstore: bind edudemo -> " "guard: the healthy driver was bound before the hang"
hasnot "$D/h1.klar" "==END==" "guard: first boot never comes up"
gboot ghang h2 list
has "$D/h2.klar" "==END==" "guard: second boot comes up"
hasnot "$D/h2.klar" "$HUNG" "guard: the hanging driver is not bound again"
has "$D/h2.klar" "drvguard: locked after a hang, drvctl retry allows hangdemo" "guard: the lock is logged"
has "$D/h2.klar" "drvstore: pkg hangdemo ok locked" "guard: boot report shows the lock"
has "$D/h2.klar" "pkg hangdemo locked after-hang" "guard: /proc/drivers shows the lock"
has "$D/h2.klar" "pkg hangdemo version=1 rank=50 sig=ok locked" "guard: drvctl list shows the lock"
has "$D/h2.klar" "drv=lowrank src=store bind=bound" "guard: the next driver takes the device over"
has "$D/h2.klar" "drvstore: bind edudemo -> " "guard: the healthy driver is not blamed and binds again"
hasnot "$D/h2.klar" "pkg edudemo locked" "guard: the healthy driver is not locked"
gboot ghang h3 retry
has "$D/h3.klar" "drvstore: pkg hangdemo ok locked" "guard: the lock survives an orderly shutdown"
has "$D/h3.klar" "load hangdemo released" "guard: retry releases while a substitute holds the device"
has "$D/h3.klar" "load edudemo not-locked" "guard: retry refuses a driver that is not locked"
gkill ghang h4 list "$HUNG"
has "$D/h4.klar" "$HUNG" "guard: the released driver gets one more try"
gboot ghang h5 list
has "$D/h5.klar" "drvstore: pkg hangdemo ok locked" "guard: it hangs again and is locked again"
has "$D/h5.klar" "==END==" "guard: the boot after that comes up"

# 2) power lost after the bind returned but before the settle time: one strike, the second in a row locks (a laptop
# switched off right after the start must not lose its Wi-Fi driver); released by retry at run time
gpkg gset-ok edudemo --name edudemo --match "pci 1234:11e8" --rights mmio
gimg gplug gset-ok
gkill gplug u1 up "==UP=="
has "$D/u1.klar" "drvstore: bound=1 failed=0" "plug: bound before the power cut"
gboot gplug u1b list
has "$D/u1b.klar" "drvstore: bound=1 failed=0" "plug: one power cut does not lock the driver"
gkill gplug u1c up "==UP=="
gkill gplug u1d up "==UP=="
has "$D/u1d.klar" "drvstore: bound=1 failed=0" "plug: an orderly start in between clears the strike"
gboot gplug u2 unlock
has "$D/u2.klar" "drvstore: pkg edudemo ok locked" "plug: the second early end in a row locks"
has "$D/u2.klar" "load edudemo locked" "plug: plain load does not override the lock"
has "$D/u2.klar" "load edudemo ok bound=1" "plug: retry releases and binds at once"
hasnot "$D/u2.klar" "pkg edudemo locked after-hang" "plug: lock gone after retry"
gboot gplug u3 list
has "$D/u3.klar" "drvstore: bound=1 failed=0" "normal: binds on the next boot after an orderly shutdown"
gboot gplug u4 list
has "$D/u4.klar" "drvstore: bound=1 failed=0" "normal: and on every boot after that"
hasnot "$D/u4.klar" "drvguard:" "normal: nothing to report"

# 3) power lost after the settle time: the bind is proven
gimg gsettle gset-ok
gkill gsettle s1 settle "==SETTLED=="
has "$D/s1.klar" "==SETTLED==" "settle: ran past the settle time"
gboot gsettle s2 list
has "$D/s2.klar" "drvstore: bound=1 failed=0" "settle: still binds after a power cut"
hasnot "$D/s2.klar" "drvguard:" "settle: no lock"

# 4) the attempt cannot be recorded (a file sits where the record directory belongs): no driver code runs
gimg gnorec gset-ok /var/lib/ "/var/lib/drvguard=$D/deny"
gboot gnorec r1 list
has "$D/r1.klar" "drvguard: not bound, attempt cannot be recorded edudemo" "norecord: refusal is logged"
hasnot "$D/r1.klar" "edudemo: ven" "norecord: the module never ran"
has "$D/r1.klar" "drv=edudemo src=store bind=failed rc=28" "norecord: /proc/drivers shows the refused bind"
has "$D/r1.klar" "==END==" "norecord: the system comes up"

# 4b) a leftover record that cannot be filed as a lock (a file sits where locked/ belongs): bind nothing
: > "$D/empty"
gimg gblind gset-ok /var/lib/ /var/lib/drvguard/ /var/lib/drvguard/binding/ "/var/lib/drvguard/binding/edudemo=$D/empty" "/var/lib/drvguard/locked=$D/deny"
gboot gblind b1 list
has "$D/b1.klar" "drvguard: not bound, attempt cannot be recorded edudemo" "blind: the unfiled record stops the bind"
hasnot "$D/b1.klar" "edudemo: ven" "blind: the module never ran"
has "$D/b1.klar" "==END==" "blind: the system comes up"
gboot gblind b2 list
hasnot "$D/b2.klar" "edudemo: ven" "blind: still not bound on the next boot"

# 5) app driver modules (drvloose) use the same guard
gimg gloose /apps/ /apps/guard.osp/ /apps/guard.osp/lib/ "/apps/guard.osp/lib/auxdemo.omod=$D/hangdemo.omod"
gkill gloose l1 list "$HUNG"
has "$D/l1.klar" "$HUNG" "loose: the app module hangs the first boot"
gboot gloose l2 loose
hasnot "$D/l2.klar" "$HUNG" "loose: not loaded again"
has "$D/l2.klar" "drvguard: locked after a hang, drvctl retry allows auxdemo" "loose: the lock is logged"
has "$D/l2.klar" "load auxdemo released" "loose: retry releases it"

# counter-proof: a kernel that records nothing loops forever
mkdir -p "$D/mut" && cp -a tools lib kernel assets boot editions firn.toolchain "$D/mut/" 2>/dev/null
ln -s "$PWD/vendor" "$D/mut/vendor"
sed -i 's/if record_attempt(state, name) \&\& drvmark.commit(state) {/if true {/' "$D/mut/kernel/bus/drvguard.fi"
if ! grep -q 'if true {' "$D/mut/kernel/bus/drvguard.fi"; then
    bad "counter-proof guard: mutation pattern gone from drvguard.fi, update the counter-proof"
elif ! FIRNLIB="$D/mut/lib" "$D/mut/tools/build-kernel.sh" "$D/k-mut.img" --stufe 0 > "$D/k-mut.txt" 2>&1; then
    bad "counter-proof guard: mutant kernel does not build"; tail -5 "$D/k-mut.txt"
else
    mv "$D/k0.img" "$D/k-good.img"; mv "$D/k-mut.img" "$D/k0.img"
    gkill gmutant m1 list "$HUNG"
    gkill gmutant m2 list "$HUNG"
    mv "$D/k-good.img" "$D/k0.img"
    has "$D/m2.klar" "$HUNG" "counter-proof guard: without the record the second boot hangs again"
    hasnot "$D/m2.klar" "==END==" "counter-proof guard: and never comes up"
fi
