# SPDX-License-Identifier: GPL-2.0-only
# shellcheck shell=bash
# Sourced by run.sh (uses its helpers: ok/bad/has/hasnot, mkimg, vm, runvm, $D).
# A replaced driver package gets one start to prove itself (kernel/bus/drvtrial.fi): a broken one, a black screen or a
# dead machine bring the installed one back without anyone touching the machine.
TR="$D/tr"
for m in trialold trialnew faultdemo dispfail; do
    bash tools/module/build.sh "$D/$m.omod" --source "module/store/$m.fi" --libdir module/store/testlib \
        > "$D/m-$m.txt" 2>&1 || { bad "trial: module $m"; tail -5 "$D/m-$m.txt"; }
done
# trpkg <variant> <module> <pci id> <version>
trpkg() {
    python3 tools/drvstore/mkpkg.py build "$TR/$1" --name swapme --module "$D/$2.omod" --version "$4" \
        --match "pci $3" --rights pci-cfg,mmio > /dev/null || bad "trial: package $1"
}
# 1234:11e8 is the edu test device (no screen), 1234:1111 QEMU's VGA (the screen).
trpkg old trialold 1234:11e8 1
trpkg new trialnew 1234:11e8 2
trpkg broken faultdemo 1234:11e8 2
trpkg scrold trialold 1234:1111 1
trpkg scrnew trialnew 1234:1111 2
trpkg scrfail dispfail 1234:1111 2
trfiles() {
    local variant=$1 dest=$2 f
    printf '%s ' "$dest/"
    for f in "$TR/$variant/swapme"/*; do printf '%s ' "$dest/$(basename "$f")=$f"; done
}
cat > "$D/tr-install.sh" <<'EOS'
drvctl install /t/new
echo ==LIVE==
cat /lib/drivers/swapme/driver.inf
echo ==NEXT==
cat /lib/drivers/.next-swapme/driver.inf
echo ==END==
EOS
cat > "$D/tr-look.sh" <<'EOS'
cat /proc/drivers
drvctl ask
echo ==LIVE==
cat /lib/drivers/swapme/driver.inf
echo ==BAD==
cat /lib/drivers/.bad-swapme/driver.inf
echo ==END==
EOS
cat > "$D/tr-wait.sh" <<'EOS'
cat /proc/drivers
sleep 60
echo ==SURVIVED==
EOS
cat > "$D/tr-keep.sh" <<'EOS'
drvctl keep swapme
echo ==LIVE==
cat /lib/drivers/swapme/driver.inf
echo ==END==
sleep 25
echo ==SURVIVED==
EOS
cat > "$D/tr-show.sh" <<'EOS'
cat /proc/drivers
echo ==END==
EOS
# trimg <case> <installed variant> <update variant>
trimg() {
    local scripts="" s
    for s in install look wait keep show; do scripts="$scripts /t/$s.sh=$D/tr-$s.sh"; done
    # shellcheck disable=SC2046,SC2086
    mkimg "tr-$1" $(trfiles "$2" /lib/drivers/swapme) $(trfiles "$3" /t/new) /etc/ $scripts
}
# trboot <case> <boot name> <script> <kernel words>: every boot of a case uses the same disk.
trboot() {
    ln -sf "d-tr-$1.img" "$D/d-$1-$2.img"
    SCRIPT=/t/$3.sh runvm "$1-$2" "$4" -device edu
}
part() { # <log> <marker> <next marker>: the text between two markers of a guest log
    awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$1"
}
installed_kept() { # <case>: the update waits, the installed package is untouched
    part "$D/$1-i.klar" LIVE NEXT > "$D/$1.live"; part "$D/$1-i.klar" NEXT END > "$D/$1.next"
    has "$D/$1.live" "version=1" "trial $1: install leaves the installed driver alone"
    has "$D/$1.next" "version=2" "trial $1: the update waits next to it"
}
came_back() { # <case>: third boot: old driver bound, update set aside
    has "$D/$1-l.klar" "trial driver old" "trial $1: next start runs the old driver"
    hasnot "$D/$1-l.klar" "trial driver new" "trial $1: next start does not run the update again"
    part "$D/$1-l.klar" LIVE BAD > "$D/$1.after"; part "$D/$1-l.klar" BAD END > "$D/$1.bad"
    has "$D/$1.after" "version=1" "trial $1: installed package is still version 1"
    has "$D/$1.bad" "version=2" "trial $1: rejected update set aside as .bad-swapme"
    hasnot "$D/$1-l.klar" "swapme locked" "trial $1: the old driver is not locked"
}
restarted() { # <case>
    has "$D/$1-t.klar" "hang: resetting the box" "trial $1: the machine restarts by itself"
    hasnot "$D/$1-t.klar" "==SURVIVED==" "trial $1: restart comes before the script ends"
}

case_good() {
    trimg good old new; trboot good i install ""; installed_kept good
    trboot good t show ""
    has "$D/good-t.klar" "drvtrial: trying update of swapme" "trial good: update gets its trial start"
    has "$D/good-t.klar" "drvtrial: new driver kept: swapme" "trial good: orderly shutdown proves a driver without screen"
    trboot good l look ""
    part "$D/good-l.klar" LIVE BAD > "$D/good.after"
    has "$D/good.after" "version=2" "trial good: the update replaced the package"
    hasnot "$D/good-l.klar" "drvtrial: trying" "trial good: no second trial"
}
case_broken() {
    trimg broken old broken; trboot broken i install ""; installed_kept broken
    trboot broken t wait ""
    has "$D/broken-t.klar" "drvtrial: update rejected, the previous driver stays: swapme" "trial broken: crash rejects"
    restarted broken
    trboot broken l look ""; came_back broken
}
case_powercut() {
    trimg powercut old new; trboot powercut i install ""
    ln -sf d-tr-powercut.img "$D/d-powercut-t.img"
    : > "$D/o-powercut-t.txt"
    SCRIPT=/t/wait.sh vm powercut-t "" -device edu -pidfile "$D/powercut.pid" &
    local guest=$! i=0
    until grep -qa "trial driver new" "$D/o-powercut-t.txt" || [ $((i += 1)) -gt 600 ]; do sleep 0.1; done
    # Kill QEMU itself, well inside the 30 s in which nothing proves the driver.
    kill -KILL "$(cat "$D/powercut.pid")" 2>/dev/null; wait "$guest" 2>/dev/null
    grep -qa "drvtrial: new driver kept" "$D/o-powercut-t.txt" \
        && bad "trial powercut: kept too early" || ok "trial powercut: nothing proven at the cut"
    trboot powercut l look ""; came_back powercut
}
case_black() {
    trimg black scrold scrnew; trboot black i install ""; installed_kept black
    trboot black t wait "drvkeep=15"
    has "$D/black-t.klar" "swapme update-awaits-answer" "trial black: /proc/drivers asks for an answer"
    has "$D/black-t.klar" "drvtrial: nobody confirmed the screen: swapme" "trial black: silence ends the trial"
    restarted black
    trboot black l look ""; came_back black
}
case_confirm() {
    trimg confirm scrold scrnew; trboot confirm i install ""
    trboot confirm t keep "drvkeep=15"
    has "$D/confirm-t.klar" "keep swapme ok" "trial confirm: the yes is accepted"
    part "$D/confirm-t.klar" LIVE END > "$D/confirm.live"
    has "$D/confirm.live" "version=2" "trial confirm: the update replaced the package at once"
    has "$D/confirm-t.klar" "==SURVIVED==" "trial confirm: no restart after the answer"
    trboot confirm l look ""
    has "$D/confirm-l.klar" "trial driver new" "trial confirm: next start runs the update"
    hasnot "$D/confirm-l.klar" "drvtrial: trying" "trial confirm: without another trial"
}
case_shutdown() {
    trimg shutdown scrold scrnew; trboot shutdown i install ""
    # The power button on a black screen is an orderly shutdown: it must not count as a yes.
    trboot shutdown t show ""
    hasnot "$D/shutdown-t.klar" "driver kept" "trial shutdown: shutting down is no yes"
    trboot shutdown l look ""; came_back shutdown
}
case_fail() {
    trimg fail scrold scrfail; trboot fail i install ""
    trboot fail t wait "gfx nocursor nokbd"
    has "$D/fail-t.klar" "takeover: scanout moved" "trial fail: the update took the screen"
    restarted fail
    trboot fail l look ""; came_back fail
}
# Counter-proof: without the deadline nothing brings a black screen back.
case_nodeadline() {
    trimg nodeadline scrold scrnew; trboot nodeadline i install ""
    trboot nodeadline t wait "drvkeep=1000"
    has "$D/nodeadline-t.klar" "==SURVIVED==" "counter-proof: a longer deadline keeps the machine up"
    hasnot "$D/nodeadline-t.klar" "hang: resetting the box" "counter-proof: the restart is the deadline's"
}

for c in good broken powercut black confirm shutdown fail nodeadline; do
    ( "case_$c" > "$D/case-$c.txt" 2>&1 ) &
done
wait
for c in good broken powercut black confirm shutdown fail nodeadline; do
    cat "$D/case-$c.txt"
    pass=$((pass + $(grep -c '^  OK ' "$D/case-$c.txt")))
    fail=$((fail + $(grep -c '^  FAIL ' "$D/case-$c.txt")))
done
