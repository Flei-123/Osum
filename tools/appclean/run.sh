#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }

STANDALONE_REMOVED="top netmon netview"
BUILD=tools/usbimg/build.sh
MINI_START=/apps/jarvismini.osp/start

standalone_gone() {
    local root=$1 name
    for name in $STANDALONE_REMOVED; do
        grep -q "^$name|" "$root/tools/loader/apps.tab" && return 1
        grep -q "^$name	" "$root/tools/svg/apps.tsv" && return 1
    done
    [ ! -e "$root/kernel/user/netmon.fi" ]
}

network_tab() {
    local root=$1 lang
    grep -q 'taskmgr.page.net' "$root/kernel/user/tmpages.fi" || return 1
    grep -rq 'tmnet.load' "$root/kernel/user/taskmgr.fi" "$root/kernel/user/taskmgr" || return 1
    for lang in en de; do
        grep -q '^taskmgr.page.net = ' "$root/locale/$lang/messages" || return 1
        grep -q '^taskmgr.net.cols = ' "$root/locale/$lang/messages" || return 1
    done
}

# Mini is a preinstalled package: its program is a payload program (never in /bin) and the recipe ships it as the bundle's start.
mini_in_bundle() {
    local root=$1
    grep -q "prog=$MINI_START" "$root/$BUILD" || return 1
    ! grep -q 'prog=/bin/jarvismini' "$root/$BUILD" || return 1
    (. "$root/tools/usbimg/presets.sh"; preset_payload_progs jarvismini) | grep -qw jarvismini || return 1
    grep -q '^datei=start bau/jarvismini.elf$' "$root/pakete/jarvismini/rezept"
}

twin_titles() {
    local root=$1 name lang
    for name in $(sed -n 's/^static mut T_TWIN: .*= "\(.*\)\\0"$/\1/p' "$root/lib/store/sysclass.fi" | sed 's/\\n/ /g'); do
        for lang in en de; do
            grep -q "^$name.title = .*Linux" "$root/locale/$lang/messages" || { echo "missing $lang title for $name"; return 1; }
        done
    done
}

settings_filters() {
    local root=$1
    grep -q 'ap_listed(ap_name_ptr(setbase.ap_n))' "$root/kernel/user/settings/setdevice.fi" || return 1
    grep -q 'sysclass.is_hidden(name) || sysclass.is_linux_twin(name)' "$root/kernel/user/settings/setdevice.fi"
}

mutant() {
    local rel=$1 from=$2 to=$3
    rm -rf "$T/m"; mkdir -p "$T/m"
    git ls-files | grep -v '^docs/shots' | tar -c -T - 2>/dev/null | tar -x -C "$T/m"
    sed -i "s#$from#$to#" "$T/m/$rel"
}

standalone_gone . && ok "top, netmon and netview are no packages or icons any more, netmon.fi is gone" || bad "standalone monitor apps still shipped"
network_tab . && ok "the task manager has a Network page (page registry, loader, both locales)" || bad "task manager Network page missing"
mini_in_bundle . && ok "JARVIS Mini lives inside its bundle: removing the app removes the program" || bad "JARVIS Mini binary still outside the bundle"
twin_titles . && ok "every Linux twin has an English and German display name naming it as Linux" || bad "Linux twin display name missing"
settings_filters . && ok "Settings > Apps hides system parts and keeps labelled Linux twins" || bad "Settings > Apps filter missing"

mutant tools/loader/apps.tab '^zip|' 'top|top|1.1.0|x|x|x|konsole|runtime\nzip|'
standalone_gone "$T/m" && bad "counter-proof: a top package row slipped through" || ok "counter-proof: a package row for top is caught"
mutant "$BUILD" "prog=$MINI_START" "prog=/bin/jarvismini"
mini_in_bundle "$T/m" && bad "counter-proof: a /bin Mini start slipped through" || ok "counter-proof: Mini started from /bin is caught"
mutant tools/usbimg/presets.sh 'jarvismini) echo "jarvismini" ;;' 'jarvismini) echo "" ;;'
mini_in_bundle "$T/m" && bad "counter-proof: Mini built as a /bin program slipped through" || ok "counter-proof: Mini missing from the package payload is caught"
mutant locale/de/messages '^galculator.title = .*' 'galculator.title = Galculator'
twin_titles "$T/m" > /dev/null && bad "counter-proof: unlabelled twin accepted" || ok "counter-proof: a twin title without Linux is caught"
mutant kernel/user/tmpages.fi 'taskmgr.page.net' 'taskmgr.page.nex'
network_tab "$T/m" && bad "counter-proof: missing Network page accepted" || ok "counter-proof: a renamed Network page key is caught"

echo "APPCLEAN: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
