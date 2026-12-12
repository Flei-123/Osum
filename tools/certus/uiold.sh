#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Counter-run of the window interaction gate (tools/certus/ui.sh) against an OLDER Certus tree: the checks the backend
# work fixed (mouse release, resize, tabs in the title bar) must FAIL there, otherwise the gate cannot tell the fixed
# backend from the broken one. Sourced by tools/certus/run.sh after ui_gate.
# Needs ok/bad/num, $OUT (built and imaged), $CERTUS_REPO, $ROOT.
# The old tree is CERTUS_OLD_REPO (any Certus tree) or, by default, CERTUS_OLD_REV unpacked from $CERTUS_REPO.
# CERTUS_NO_OLD=1 skips the counter-run.

# Last Certus main before the OrientOS backend fixes: it already follows the split host, so it builds and shows the bugs.
CERTUS_OLD_REV=${CERTUS_OLD_REV:-b53b867b}

# Checks (message prefix of ui.sh) that must fail on the old tree: no mouse release, no resize, two bars.
OLD_MUST_FAIL=("click on the box" "maximised, the page reaches the right" "not two bars")
OLD_MUST_PASS="the page is on the screen"

# ui_old_image <dir> <elf>: an output directory that shares everything with $OUT except the Certus program.
ui_old_image() {
    local dir=$1 elf=$2
    rm -rf "$dir"
    cp -rs "$(readlink -f "$OUT")/." "$dir"
    rm -f "$dir/bin/certus"; rm -rf "$dir/platte"
    cp "$elf" "$dir/bin/certus"
    LADEN_STAND="$dir/stand" bash tools/loader/abbild.sh "$dir" > "$dir/abbild.log" 2>&1
}

# ui_old_tree: sets CERTUS_OLD_REPO; the pinned commit is unpacked (no worktree metadata in the Certus repo to clean up).
ui_old_tree() {
    [ -z "${CERTUS_OLD_REPO:-}" ] || return 0
    CERTUS_OLD_REPO=${OUT%/}-old-tree
    rm -rf "$CERTUS_OLD_REPO"; mkdir -p "$CERTUS_OLD_REPO"
    git -C "$CERTUS_REPO" archive "$CERTUS_OLD_REV" | tar -x -C "$CERTUS_OLD_REPO"
}

# The support trees come from the current tree (same Firn pin); an old tree may predate tools/osum/support.sh.
ui_old_build() { # <elf>
    local support=$OUT/old-support
    bash "$CERTUS_REPO/tools/osum/support.sh" "$support" > "$OUT/old-support.log" 2>&1 || return 1
    CERTUS_REPO=$CERTUS_OLD_REPO CERTUS_SUPPORT=$support bash kernel/user/certus/build.sh "$1" > "$OUT/old-build.log" 2>&1
}

ui_old_gate() {
    local dir=${OUT%/}-old elf=$OUT/old-certus.elf msg
    [ -z "${CERTUS_NO_OLD:-}" ] || return 0
    ui_old_tree || { bad "old tree: cannot unpack $CERTUS_OLD_REV from $CERTUS_REPO"; return; }
    [ -d "$CERTUS_OLD_REPO/lib/browser" ] || { bad "old tree: no Certus tree in $CERTUS_OLD_REPO"; return; }
    ui_old_build "$elf" || { bad "old tree: build failed (see $OUT/old-build.log)"; return; }
    ui_old_image "$dir" "$elf" || { bad "old tree: image failed (see $dir/abbild.log)"; return; }
    : > "$dir/passed.txt"; : > "$dir/failed.txt"
    (
        OUT=$dir; SHOTS=$dir/shots   # the old tree must not overwrite the documented screen shots
        ok() { echo "$1" >> "$dir/passed.txt"; }
        bad() { echo "$1" >> "$dir/failed.txt"; }
        num() { if [ "${2:-}" -"$3" "$4" ] 2>/dev/null; then ok "$1: $2"; else bad "$1: $2"; fi; }
        hat() { grep -qaF "$2" "$1" 2>/dev/null && ok "$3" || bad "$3"; }
        ui_page; ui_scale_case s100
    )
    grep -q "$OLD_MUST_PASS" "$dir/passed.txt" \
        && ok "old tree: the page is on the screen, so the other results mean something" \
        || { bad "old tree: no page on the screen, the counter-run proves nothing"; return; }
    for msg in "${OLD_MUST_FAIL[@]}"; do
        grep -q "$msg" "$dir/failed.txt" \
            && ok "old tree: '$msg' fails, as it must" \
            || bad "old tree: '$msg' passes, the gate cannot tell the old state apart"
    done
}
