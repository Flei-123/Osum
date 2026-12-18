#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
BASE=${BASE:-7c767dae}
TMPD=${TM2_OUT:-$(mktemp -d)}
mkdir -p "$TMPD"
BWT=""
cleanup() {
    [ -n "${TM2_OUT:-}" ] || rm -rf "$TMPD"
    if [ -n "$BWT" ]; then git worktree remove --force "$BWT" >/dev/null 2>&1; fi
}
trap cleanup EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
num() { local name=$1 val=$2 op=$3 want=$4
    if [ -z "${val:-}" ]; then bad "$name: no number (expected $op $want)"; return; fi
    if [ "$val" -"$op" "$want" ] 2>/dev/null; then ok "$name: $val"
    else bad "$name: $val, expected $op $want"; fi
}
cnt() { grep -ac "$2" "$1" 2>/dev/null || true; }

. tools/lib/firnenv.sh
command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "TASKMGR2: skipped, no qemu"; exit 0; }

drive() {
    local tree=$1 out=$2 plan=$3
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes \
        app=/bin/taskmgr,report,takt,500 wait=14 last=400 extra="wighalt=120" \
        plan="$plan" > "$out.log" 2>&1 )
}

# The tree before S1 no longer builds with the current Firn toolchain; its counter-proofs are skipped (not passed) then.
BASE_BUILDS=0
base_num() {
    if [ "$BASE_BUILDS" = 1 ]; then num "$@"; else printf '  SKIP  %s (BASE tree does not build)\n' "$1"; fi
}

echo "== 1. context menu on a process row =="
ctx_menu_row_ok() {
    local sc=$1/serial.txt lpid cpid
    lpid=$(grep -a '^taskmgr: row' "$sc" | grep 'name=launcher' | head -1 | grep -oE ' pid=[0-9]+' | sed 's/.*=//')
    cpid=$(grep -a '^taskmgr: ctx n=' "$sc" | head -1 | sed -E 's/.* pid=([0-9]+).*/\1/')
    [ -n "${lpid:-}" ] && [ "$lpid" = "${cpid:-y}" ]
}
# Rows re-sort by CPU between the plan reading the list and the click; retry like the Delete plan does.
for try in 1 2 3; do
    rm -rf "$TMPD/c"
    drive "$ROOT" "$TMPD/c" "$ROOT/tools/taskmgr2/ctx.txt" || bad "build ctx"
    ctx_menu_row_ok "$TMPD/c" && break
    echo "  NOTE  the menu opened on another row (CPU re-sort under load), run $try of 3"
done
SC="$TMPD/c/serial.txt"
num "plan targets not found" "$(cnt "$TMPD/c/plan.log" 'TARGET NOT FOUND')" eq 0
num "menu opened (2 row clicks, 1 header miss)" "$(cnt "$SC" '^taskmgr: ctx n=')" eq 2
num "menu on the launcher (an app) has exactly 3 rows" "$(grep -a '^taskmgr: ctx n=' "$SC" | head -1 | sed -E 's/.*ctx n=([0-9]+).*/\1/')" eq 3
LPID=$(grep -a '^taskmgr: row' "$SC" | grep 'name=launcher' | head -1 | grep -oE ' pid=[0-9]+' | sed 's/.*=//')
CPID=$(grep -a '^taskmgr: ctx n=' "$SC" | head -1 | sed -E 's/.* pid=([0-9]+).*/\1/')
[ -n "${LPID:-}" ] && [ "${LPID:-x}" = "${CPID:-y}" ] && ok "menu belongs to the clicked row (pid $CPID)" || bad "menu pid ${CPID:-?}, row pid ${LPID:-?}"
num "exactly one pick (Escape picks nothing)" "$(cnt "$SC" '^taskmgr: ctx pick act=')" eq 1
num "picked action is details (2)" "$(grep -a '^taskmgr: ctx pick act=' "$SC" | head -1 | sed -E 's/.*act=([0-9]+).*/\1/')" eq 2
num "no end-task question asked" "$(cnt "$SC" '^taskmgr: ask pid=')" eq 0
BOX=$(python3 -I tools/toolbench/klickplan.py "$SC" ctxbox 2>/dev/null)
if [ -n "$BOX" ] && [ -s "$TMPD/c/c00_before.ppm" ] && [ -s "$TMPD/c/c01_open.ppm" ] && [ -s "$TMPD/c/c02_closed.ppm" ]; then
    python3 -I - "$TMPD/c" "$BOX" > "$TMPD/ctxpix.txt" 2>&1 <<'PY'
import sys
from PIL import Image, ImageChops
d, box = sys.argv[1], [int(v) for v in sys.argv[2].split(",")]
x, y, w, h = box
def crop(n):
    return Image.open("%s/%s.ppm" % (d, n)).convert("RGB").crop((x, y, x + w, y + h))
def frac(a, b):
    diff = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 24 else 0)
    return diff.histogram()[255] / float(w * h)
flip = frac(crop("c01_open"), crop("c02_closed"))
print("menu_open_vs_closed=%.3f" % flip)
raise SystemExit(0 if flip > 0.15 else 1)
PY
    [ $? -eq 0 ] && ok "menu is painted and Escape changes the area ($(cat "$TMPD/ctxpix.txt"))" || bad "menu pixels: $(cat "$TMPD/ctxpix.txt")"
else
    bad "no menu box or photos"
fi

echo
echo "== 2. search field filters the list =="
drive "$ROOT" "$TMPD/s" "$ROOT/tools/taskmgr2/search.txt" || bad "build search"
SS="$TMPD/s/serial.txt"
num "plan targets not found" "$(cnt "$TMPD/s/plan.log" 'TARGET NOT FOUND')" eq 0
ALL=$(grep -a '^taskmgr: group' "$SS" | head -1 >/dev/null; grep -a '^taskmgr: row' "$SS" | grep -oE ' pid=[0-9]+' | sort -u | wc -l)
NOMATCH=$(grep -a '^taskmgr: search n=' "$SS" | sed -E 's/.*n=([0-9]+).*/\1/' | sed -n 3p)
LAST=$(grep -a '^taskmgr: search n=' "$SS" | tail -1 | sed -E 's/.*n=([0-9]+).*/\1/')
echo "        search values: $(grep -a '^taskmgr: search n=' "$SS" | sed -E 's/.*n=([0-9]+).*/\1/' | tr '\n' ' ') (processes: $ALL)"
num "typing 'zzq' leaves no process rows" "${NOMATCH:-99}" le 3
num "typing 'laun' leaves a heading and the launcher" "${LAST:-0}" eq 2
num "an empty field shows all rows again" "$(grep -a '^taskmgr: search n=' "$SS" | sed -E 's/.*n=([0-9]+).*/\1/' | sort -n | tail -1)" ge $((ALL + 2))

echo
echo "== 3. performance page: five resource tiles, details grid =="
drive_perf() {
    local tree=$1 out=$2
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes \
        app=/bin/taskmgr,report,takt,500,performance wait=14 last=400 extra="wighalt=120" \
        plan="$tree/tools/taskmgr2/perf.txt" > "$out.log" 2>&1 )
}
drive_perf "$ROOT" "$TMPD/p" || bad "build perf"
SP="$TMPD/p/serial.txt"
num "plan targets not found" "$(cnt "$TMPD/p/plan.log" 'TARGET NOT FOUND')" eq 0
num "resource tiles" "$(grep -a '^taskmgr: perf sel=0' "$SP" | head -1 | sed -E 's/.* tiles=([0-9]+).*/\1/')" eq 5
num "CPU details grid has 6 values" "$(grep -a '^taskmgr: perf sel=0' "$SP" | head -1 | sed -E 's/.* stats=([0-9]+).*/\1/')" eq 6
num "Memory tile selects Memory" "$(cnt "$SP" '^taskmgr: perf sel=1')" ge 1
num "GPU tile selects GPU" "$(cnt "$SP" '^taskmgr: perf sel=4')" ge 1
num "Disk tile selects Disk" "$(cnt "$SP" '^taskmgr: perf sel=2')" ge 1
num "GPU details: 5 values (utilization, memory, frames, frame time, adapter)" "$(grep -a '^taskmgr: perf sel=4' "$SP" | head -1 | sed -E 's/.* stats=([0-9]+).*/\1/')" eq 5
python3 -I tools/taskmgr2/gpucheck.py "$SP" > "$TMPD/dash.txt" 2>&1
[ $? -eq 0 ] && ok "GPU page: real adapter name, framebuffer without ratio bar, never 0 ($(cat "$TMPD/dash.txt" | cut -c1-160))" || bad "GPU page: $(cat "$TMPD/dash.txt" | cut -c1-240)"
# Counter-proof: the page of 12.12. (adapter "fb", memory 15,8 MiB / 15,8 MiB) must be red for the same check.
printf '%s\n' 'taskmgr: perf sel=4 tiles=5 stats=5' 'taskmgr: perf stat 0 lab=Utilization val=--' \
    'taskmgr: perf stat 1 lab=GPU memory val=15,8 MiB / 15,8 MiB' 'taskmgr: perf stat 2 lab=Frames val=240' 'taskmgr: perf stat 3 lab=Frame time val=--' 'taskmgr: perf stat 4 lab=Adapter val=fb' > "$TMPD/oldgpu.txt"
python3 -I tools/taskmgr2/gpucheck.py "$TMPD/oldgpu.txt" > /dev/null 2>&1 && bad "counter-proof: the old GPU page (fb, full bar) passes the check" || ok "counter-proof: the old GPU page (adapter fb, 15,8 / 15,8 MiB) is red"
# Fake Intel page: shared memory as one value, real name, frames per second. It needs the CPU grid line too.
printf '%s\n' 'taskmgr: perf sel=0 tiles=5 stats=6' 'taskmgr: perf stat 0 lab=Context switches val=--' 'taskmgr: perf sel=4 tiles=5 stats=5' 'taskmgr: perf stat 0 lab=Utilization val=--' \
    'taskmgr: perf stat 1 lab=Shared GPU memory val=15,8 MiB' 'taskmgr: perf stat 2 lab=Frames/s val=59,9' 'taskmgr: perf stat 3 lab=Frame time val=--' 'taskmgr: perf stat 4 lab=Adapter val=Intel Iris Xe (TGL)' > "$TMPD/inteltext.txt"
python3 -I tools/taskmgr2/gpucheck.py "$TMPD/inteltext.txt" > /dev/null 2>&1 && ok "Intel page text (shared memory, Iris Xe, frames/s) passes the check" || bad "Intel page text fails the check"

echo
echo "== 4. counter-proof: the tree before S1 fails the same plans =="
BWT="$TMPD/basewt"
if git worktree add --detach "$BWT" "$BASE" >/dev/null 2>&1; then
    firnenv_prepare_old_tree "$BWT"
    mkdir -p "$BWT/tools/taskmgr2"
    cp firn.toolchain "$BWT/firn.toolchain"
    ( cd tools && tar cf - --exclude=build-kernel.sh --exclude=taskmgr2 . ) | ( cd "$BWT/tools" && tar xf - )
    printf '#!/usr/bin/env bash\nexec bash %s/tools/mkfsfi/mkfs.sh "$@"\n' "$ROOT" > "$BWT/tools/mkfsfi/mkfs.sh"
    cp tools/taskmgr2/ctx.txt tools/taskmgr2/search.txt tools/taskmgr2/perf.txt tools/taskmgr2/eff.txt tools/taskmgr2/users.txt tools/taskmgr2/del.txt tools/taskmgr2/history.txt tools/taskmgr2/services.txt tools/taskmgr2/network.txt tools/taskmgr2/svc.state "$BWT/tools/taskmgr2/"
    drive "$BWT" "$TMPD/bc" "$BWT/tools/taskmgr2/ctx.txt" || true
    drive "$BWT" "$TMPD/bs" "$BWT/tools/taskmgr2/search.txt" || true
    [ -s "$TMPD/bc/serial.txt" ] && BASE_BUILDS=1
    base_num "BASE $BASE: no context menu opens" "$(cnt "$TMPD/bc/serial.txt" '^taskmgr: ctx n=')" eq 0
    base_num "BASE $BASE: no search events" "$(cnt "$TMPD/bs/serial.txt" '^taskmgr: search n=')" eq 0
    drive_perf "$BWT" "$TMPD/bp" || true
    base_num "BASE $BASE: no resource tiles" "$(cnt "$TMPD/bp/serial.txt" '^taskmgr: perf sel=')" eq 0
    base_num "BASE $BASE: plan cannot find its targets" "$(( $(cnt "$TMPD/bc/plan.log" 'TARGET NOT FOUND') + $(cnt "$TMPD/bs/plan.log" 'TARGET NOT FOUND') ))" ge 1
else
    bad "cannot create the BASE worktree $BASE"
fi

echo
echo "== 5. S5: thread/disk counters, Efficiency mode =="
drive_eff() {
    local tree=$1 out=$2
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes \
        app=/bin/taskmgr,report,takt,500 wait=14 last=400 extra="wighalt=120" \
        plan="$tree/tools/taskmgr2/eff.txt" > "$out.log" 2>&1 )
}
drive_eff "$ROOT" "$TMPD/e" || bad "build eff"
SE="$TMPD/e/serial.txt"
num "plan targets not found" "$(cnt "$TMPD/e/plan.log" 'TARGET NOT FOUND')" eq 0
num "row reports carry thr= (rows)" "$(grep -a '^taskmgr: row' "$SE" | grep -c ' thr=[1-9]')" ge 1
num "row reports with thr=0 for live user rows" "$(grep -a '^taskmgr: row' "$SE" | grep -a 'name=taskmgr' | grep -c ' thr=0 ')" eq 0
num "taskmgr reads its image: dr > 0" "$(grep -a '^taskmgr: row' "$SE" | grep -a 'name=taskmgr' | sed -E 's/.* dr=([0-9]+) .*/\1/' | sort -n | tail -1)" gt 0
num "menu on an app row has 3 rows" "$(grep -a '^taskmgr: ctx n=' "$SE" | head -1 | sed -E 's/.*ctx n=([0-9]+).*/\1/')" eq 3
num "menu on a system row has exactly 2 rows (no Efficiency mode)" "$(grep -a '^taskmgr: ctx n=' "$SE" | sed -n 2p | sed -E 's/.*ctx n=([0-9]+).*/\1/')" eq 2
num "exactly one Efficiency pick (act 3)" "$(cnt "$SE" '^taskmgr: ctx pick act=3')" eq 1
EPID=$(grep -a '^taskmgr: prio pid=' "$SE" | head -1 | sed -E 's/.*pid=([0-9]+).*/\1/')
CPID=$(grep -a '^taskmgr: ctx n=' "$SE" | head -1 | sed -E 's/.* pid=([0-9]+).*/\1/')
[ -n "${EPID:-}" ] && [ "$EPID" = "$CPID" ] && ok "priority change targets the clicked row (pid $EPID)" || bad "prio pid ${EPID:-?}, clicked pid ${CPID:-?}"
num "SETPRIO accepted (rc 0)" "$(grep -a '^taskmgr: prio pid=' "$SE" | head -1 | sed -E 's/.* rc=([0-9]+).*/\1/')" eq 0
num "priority went normal -> efficiency (new=1)" "$(grep -a '^taskmgr: prio pid=' "$SE" | head -1 | sed -E 's/.* new=([0-9]+).*/\1/')" eq 1
num "old priority was normal (2)" "$(grep -a '^taskmgr: prio pid=' "$SE" | head -1 | sed -E 's/.* old=([0-9]+).*/\1/')" eq 2
num "the row reports prio=1 after the pick" "$(grep -a '^taskmgr: row' "$SE" | grep -a " pid=$EPID " | grep -c ' prio=1 ')" ge 1
num "the row reported prio=2 before the pick" "$(grep -a '^taskmgr: row' "$SE" | grep -a " pid=$EPID " | grep -c ' prio=2 ')" ge 1
if [ -n "$BWT" ] && [ -d "$BWT" ]; then
    drive_eff "$BWT" "$TMPD/be" || true
    base_num "BASE $BASE: rows carry no thr=" "$(grep -a '^taskmgr: row' "$TMPD/be/serial.txt" | grep -c ' thr=')" eq 0
    base_num "BASE $BASE: no priority change" "$(cnt "$TMPD/be/serial.txt" '^taskmgr: prio pid=')" eq 0
fi

echo
echo "== 6. S3/S6: Users page, Delete = End task, FPS only from /proc/frames =="
drive_users() {
    local tree=$1 out=$2
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes \
        app=/bin/taskmgr,report,takt,500,users wait=14 last=400 extra="wighalt=120" \
        plan="$tree/tools/taskmgr2/users.txt" > "$out.log" 2>&1 )
}
drive_del() {
    local tree=$1 out=$2
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes \
        app=/bin/taskmgr,report,takt,500 wait=14 last=400 extra="wighalt=120" \
        plan="$tree/tools/taskmgr2/del.txt" > "$out.log" 2>&1 )
}
drive_del_retry() {
    local tree=$1 out=$2 try=1
    drive_del "$tree" "$out" || return 1
    while [ "$(cnt "$out/serial.txt" '^taskmgr: ask pid=')" != 1 ] && [ "$try" -lt 3 ]; do
        echo "  NOTE  delete asked $(cnt "$out/serial.txt" '^taskmgr: ask pid=') times (scripted clicks are timing-bound under load), run $((try + 1)) of 3"
        rm -rf "$out"
        try=$((try + 1))
        drive_del "$tree" "$out" || return 1
    done
}
drive_users "$ROOT" "$TMPD/u" || bad "build users"
SU="$TMPD/u/serial.txt"
num "plan targets not found" "$(cnt "$TMPD/u/plan.log" 'TARGET NOT FOUND')" eq 0
num "users page reports at least one owner" "$(grep -a '^taskmgr: users n=' "$SU" | head -1 | sed -E 's/.*users n=([0-9]+).*/\1/')" ge 1
num "the owner list names uid 0 (system tasks)" "$(grep -a '^taskmgr: users n=' "$SU" | head -1 | grep -c ' uid=0 ')" eq 1
num "owner rows add up to the live tasks (cnt sum >= 5)" "$(grep -a '^taskmgr: users n=' "$SU" | head -1 | grep -oE ' cnt=[0-9]+' | sed 's/.*=//' | awk '{s+=$1} END{print s+0}')" ge 5
num "no row report carries fps= without /proc/frames (shown as --)" "$(grep -a '^taskmgr: row' "$SU" | grep -c ' fps=')" eq 0
drive_del_retry "$ROOT" "$TMPD/d" || bad "build del"
SD="$TMPD/d/serial.txt"
num "plan targets not found" "$(cnt "$TMPD/d/plan.log" 'TARGET NOT FOUND')" eq 0
DPID=$(grep -a '^taskmgr: pick' "$SD" | tail -1 | sed -E 's/.*pick pid=([0-9]+).*/\1/')
APID=$(grep -a '^taskmgr: ask pid=' "$SD" | head -1 | sed -E 's/.*ask pid=([0-9]+).*/\1/')
num "Delete on the chosen row asks once" "$(cnt "$SD" '^taskmgr: ask pid=')" eq 1
[ -n "${APID:-}" ] && [ "${APID:-x}" = "${DPID:-y}" ] && ok "the question is about the chosen row (pid $APID)" || bad "question pid ${APID:-?}, chosen pid ${DPID:-?}"
if [ -n "$BWT" ] && [ -d "$BWT" ]; then
    drive_del "$BWT" "$TMPD/bd" || true
    base_num "BASE $BASE: Delete asks nothing" "$(cnt "$TMPD/bd/serial.txt" '^taskmgr: ask pid=')" eq 0
    drive_users "$BWT" "$TMPD/bu" || true
    base_num "BASE $BASE: no users page report" "$(cnt "$TMPD/bu/serial.txt" '^taskmgr: users n=')" eq 0
fi

echo
echo "== 7. r1600: App history + Services pages from real sources =="
drive_hist() {
    local tree=$1 out=$2
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes \
        app=/bin/taskmgr,report,takt,500,history wait=14 last=400 extra="wighalt=120" \
        plan="$tree/tools/taskmgr2/history.txt" > "$out.log" 2>&1 )
}
drive_svc() {
    local tree=$1 out=$2
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes svcstate="$tree/tools/taskmgr2/svc.state" \
        app=/bin/taskmgr,report,takt,500,services wait=14 last=400 extra="wighalt=120" \
        plan="$tree/tools/taskmgr2/services.txt" > "$out.log" 2>&1 )
}
drive_net() {
    local tree=$1 out=$2
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes \
        app=/bin/taskmgr,report,takt,500,network wait=14 last=400 extra="wighalt=120" \
        plan="$tree/tools/taskmgr2/network.txt" > "$out.log" 2>&1 )
}
drive_hist "$ROOT" "$TMPD/h" || bad "build history"
SH="$TMPD/h/serial.txt"
num "history plan targets not found" "$(cnt "$TMPD/h/plan.log" 'TARGET NOT FOUND')" eq 0
num "history reports at least 3 apps" "$(grep -a '^taskmgr: history n=' "$SH" | tail -1 | sed -E 's/.*n=([0-9]+).*/\1/')" ge 3
num "taskmgr itself is in the history and running (live=1)" "$(grep -a '^taskmgr: hist r=' "$SH" | tail -12 | grep -a 'name=taskmgr' | grep -c ' live=1 ')" ge 1
num "taskmgr burned CPU ticks (ticks >= 1)" "$(grep -a '^taskmgr: hist r=' "$SH" | grep -a 'name=taskmgr' | sed -E 's/.* ticks=([0-9]+) .*/\1/' | sort -n | tail -1)" ge 1
num "history rows are ranked by CPU (no later row has more ticks)" "$(grep -a '^taskmgr: hist r=' "$SH" | sed -E 's/^taskmgr: hist r=([0-9]+) ticks=([0-9]+) .*/\1 \2/' | awk '$1==0 {p=$2; next} $2>p {bad++} {p=$2} END{print bad+0}')" eq 0
num "every history row says net=<bytes> or net=- (never a bare zero guess)" "$(grep -a '^taskmgr: hist r=' "$SH" | grep -avc ' net=[0-9-]')" eq 0
drive_svc "$ROOT" "$TMPD/v" || bad "build services"
SV="$TMPD/v/serial.txt"
num "services plan targets not found" "$(cnt "$TMPD/v/plan.log" 'TARGET NOT FOUND')" eq 0
num "services page lists the 3 rows of /run/svc.state" "$(grep -a '^taskmgr: services n=' "$SV" | tail -1 | sed -E 's/.*n=([0-9]+).*/\1/')" eq 3
num "running service carries pid 7, 2 starts" "$(grep -a '^taskmgr: svc r=' "$SV" | grep -a 'name=blink' | grep -ac ' pid=7 starts=2 fails=0 state=running')" ge 1
num "failed service carries 2 failures" "$(grep -a '^taskmgr: svc r=' "$SV" | grep -a 'name=sshd' | grep -ac ' fails=2 state=failed')" ge 1
drive_net "$ROOT" "$TMPD/w" || bad "build network"
SW="$TMPD/w/serial.txt"
num "network plan targets not found" "$(cnt "$TMPD/w/plan.log" 'TARGET NOT FOUND')" eq 0
num "network page opens from taskmgr://network and reports its rows" "$(grep -a '^taskmgr: network n=' "$SW" | tail -1 | sed -E 's/.*n=([0-9]+).*/\1/' | grep -c .)" ge 1
num "every network row names protocol, state and program" "$(grep -a '^taskmgr: conn r=' "$SW" | grep -avc ' proto=.* state=.* name=')" eq 0
if [ -n "$BWT" ] && [ -d "$BWT" ]; then
    drive_hist "$BWT" "$TMPD/bh" || true
    base_num "BASE $BASE: no history report" "$(cnt "$TMPD/bh/serial.txt" '^taskmgr: history n=')" eq 0
    drive_svc "$BWT" "$TMPD/bv" || true
    base_num "BASE $BASE: no services report" "$(cnt "$TMPD/bv/serial.txt" '^taskmgr: services n=')" eq 0
    drive_net "$BWT" "$TMPD/bw" || true
    base_num "BASE $BASE: no network report" "$(cnt "$TMPD/bw/serial.txt" '^taskmgr: network n=')" eq 0
fi

echo
echo "== 8. r1618: Alt+Left / Alt+Right walk the visited pages =="
drive_nav() {
    local tree=$1 out=$2 plan=$3
    ( cd "$tree" && FIRNLIB="$tree/lib" bash tools/toolbench/build.sh "$out" desk=yes \
        app=/bin/taskmgr,report,takt,500 wait=14 last=400 extra="wighalt=120" \
        plan="$plan" > "$out.log" 2>&1 )
}
pages() { grep -a '^taskmgr: page=' "$1" | sed -E 's/^taskmgr: page=([0-9]+).*/\1/' | tr '\n' ' '; }
drive_nav_retry() {
    local out=$1 plan=$2 want=$3 try=1
    drive_nav "$ROOT" "$out" "$plan" || return 1
    while [ "$(pages "$out/serial.txt")" != "$want" ] && [ "$try" -lt 3 ]; do
        echo "  NOTE  page sequence '$(pages "$out/serial.txt")' != '$want' (scripted clicks are timing-bound under load), run $((try + 1)) of 3"
        rm -rf "$out"
        try=$((try + 1))
        drive_nav "$ROOT" "$out" "$plan" || return 1
    done
}
drive_nav_retry "$TMPD/n" "$ROOT/tools/taskmgr2/nav.txt" "1 4 1 0 1 4 " || bad "build nav"
SN="$TMPD/n/serial.txt"
num "nav plan targets not found" "$(cnt "$TMPD/n/plan.log" 'TARGET NOT FOUND')" eq 0
[ "$(pages "$SN")" = "1 4 1 0 1 4 " ] && ok "page sequence click 1, click 4, Alt+Left x3, Alt+Right x3 = 1 4 1 0 1 4" || bad "page sequence '$(pages "$SN")', expected '1 4 1 0 1 4 '"
NAVY=$(grep -a '^taskmgr: rect id=2 kind=6 x=8 ' "$SN" | sed -E 's/.* y=([0-9]+) .*/\1/' | sort -u | tr '\n' ' ')
[ "$(echo $NAVY | wc -w)" -eq 1 ] && ok "page list stays at one y on every page (y=$NAVY)" || bad "page list moves between pages (y values: $NAVY)"
drive_nav_retry "$TMPD/n0" "$ROOT/tools/taskmgr2/nav0.txt" "1 4 " || true
[ "$(pages "$TMPD/n0/serial.txt")" = "1 4 " ] && ok "counter-proof: plain Left/Right keys change no page (1 4)" || bad "counter-proof: pages '$(pages "$TMPD/n0/serial.txt")', expected '1 4 '"
echo
if [ "$fail" -eq 0 ]; then echo "TASKMGR2: $pass passed, 0 failed"; exit 0; fi
echo "TASKMGR2: $pass passed, $fail FAILED"
exit 1
