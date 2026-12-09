#!/usr/bin/env bash
#
# tools/check-ui.sh          check
# tools/check-ui.sh --list   also print the offending lines
#
# Rule (docs/ui-system.md): fUi is the only way to draw UI. Programs may
# import lib/fui and the fuiscene/fuiapp stack directly; what they may not do
# is draw controls with raw primitives next to it. Checked recursively over
# every .fi file under kernel/user:
#   1. no raw uitextat drawing calls (a program painting its own control);
#   2. the legacy raw-draw module uikit.uidraw only in its known users
#      (ratchet: the list below may only shrink, a new importer is red);
#   3. kernel/user/fuiapp/host/hdraw.fi has no second implementation that
#      paints around fuib;
#   4. the window server (kernel/ui/wm.fi) draws its caption glyphs with
#      fui.core, never with its own pixel setters.
set -u
cd "$(dirname "$0")/.."

LIST=0
[[ ${1:-} == --list ]] && LIST=1

ALLOWED_RAW="kernel/user/fuiapp/host/hdraw.fi kernel/user/icont.fi kernel/user/fuib.fi"
RAW_CALL='uitextat\.(rect|hline|vline|frame|frame3|px|rrect|rframe|rring|vrect|vkreis|divider|drop_shadow)\('

# Known importers of uikit.uidraw (raw rect/disc drawing taken over from
# wlibc). Remove a line when its file moves to fUi; never add one.
KNOWN_UIDRAW="
kernel/user/desktop.fi
kernel/user/fuiapp/host/event/hevkey.fi
kernel/user/fuiapp/host/layout/hlcard.fi
kernel/user/fuiapp/host/layout/hlsep.fi
kernel/user/fuiapp/host/window/hwring.fi
kernel/user/fuib.fi
kernel/user/icont.fi
kernel/user/taskbar/paint/tbpframe.fi
kernel/user/taskbar/paint/tbphint.fi
kernel/user/taskbar/paint/tbpnet.fi
kernel/user/uikit/uiglyph.fi
kernel/user/uikit/uiicon.fi
kernel/user/uikit/uitextat.fi
kernel/user/uikit/uiwallpaper.fi
kernel/user/uitheme/thengine.fi
"

# hdraw.fi functions that are rightly raw (canvas background, diagrams,
# separators, image blits): they have no fUi control counterpart.
EXCEPTIONS_LIB="paint_bg paint_canvas paint_curve paint_graph draw_line paint_image image_paint draw_point draw_separator paint_sep draw_icon draw_edge3 draw_frame say_rects"

# Kernel caption shape functions that must not set pixels themselves.
KERNEL_SHAPES="cg_mal"

. tools/lib/summary.sh
summary_begin CHECK-UI
failures=0
findings=""

fail() {
    failures=$((failures + 1))
    findings+="  $1"$'\n'
}

in_list() {
    local item=$1 list=$2 e
    for e in $list; do
        [[ $item == "$e" ]] && return 0
    done
    return 1
}

FILES=$(find kernel/user -name '*.fi' | sort)

check_raw_calls() {
    local f n
    for f in $FILES; do
        in_list "$f" "$ALLOWED_RAW" && continue
        n=$(grep -acE "$RAW_CALL" "$f" || true)
        [[ ${n:-0} -eq 0 ]] && continue
        fail "$f: $n raw draw calls (paints its own control)"
        [[ $LIST == 1 ]] && grep -anE "$RAW_CALL" "$f" | head -10 | sed 's/^/      /'
    done
}

check_uidraw_ratchet() {
    local users f
    users=$(grep -rlaE '^import uikit\.uidraw$' kernel/user --include='*.fi' | sort)
    for f in $users; do
        in_list "$f" "$KNOWN_UIDRAW" || fail "$f: new importer of uikit.uidraw (draw with fUi instead)"
    done
    for f in $KNOWN_UIDRAW; do
        in_list "$f" "$users" || fail "$f: no longer imports uikit.uidraw, remove it from KNOWN_UIDRAW"
    done
}

check_hdraw() {
    local fns fn rest=""
    fns=$(awk '
        /^fn /   { if (name != "" && raw > 0 && lib == 0) print name;
                   name = $2; sub(/\(.*/, "", name); raw = 0; lib = 0; next }
        /uitextat\.(rect|hline|vline|frame|frame3|px|rrect|rframe|rring|vrect|vkreis|divider|drop_shadow)\(/ { raw++ }
        /fuib\./ { lib++ }
        END      { if (name != "" && raw > 0 && lib == 0) print name }
    ' kernel/user/fuiapp/host/hdraw.fi)
    for fn in $fns; do
        in_list "$fn" "$EXCEPTIONS_LIB" || rest+=" $fn"
    done
    [[ -n $rest ]] && fail "kernel/user/fuiapp/host/hdraw.fi paints around fUi (second implementation):$rest"
}

check_kernel_wm() {
    [[ -f kernel/ui/wm.fi ]] || return 0
    grep -qE '^import fui\.core' kernel/ui/wm.fi \
        || fail "kernel/ui/wm.fi does not import fui.core (draws its caption glyphs itself)"
    local raw
    raw=$(awk -v list="$KERNEL_SHAPES" '
        BEGIN { n = split(list, L, " "); for (k = 1; k <= n; k++) W[L[k]] = 1 }
        /^fn / { if (name != "" && W[name] && raw > 0) print name " (" raw " raw pixel setters)";
                 name = $2; sub(/\(.*/, "", name); raw = 0; next }
        /^[[:space:]]*\/\// { next }
        /cap_px\(|cap_h\(|cap_box\(|cap_box_thick\(|fb\.pixel\(/ { raw++ }
        END { if (name != "" && W[name] && raw > 0) print name " (" raw " raw pixel setters)" }
    ' kernel/ui/wm.fi kernel/ui/wm/wmcaption.fi)
    [[ -n $raw ]] && fail "kernel/ui/wm.fi caption shapes set pixels instead of using fui.core: $raw"
    # One offset for both axes centred the close cross wrongly (tools/fui/kernvergleich.py).
    if grep -vE '^[[:space:]]*//' kernel/ui/wm.fi | grep -qE 'let off: i64 = \(d - \(kn \+ sb - 1\)\) / 2'; then
        fail "kernel/ui/wm.fi: the private close-cross offset is back"
    fi
}

CHECK_COUNT=4
check_raw_calls
check_uidraw_ratchet
check_hdraw
check_kernel_wm

echo "== UI IS DRAWN WITH fUi (kernel/user, recursive) =="
if [[ $failures -gt 0 ]]; then
    echo
    echo "FAILED: $failures finding(s):"
    printf '%s' "$findings"
    echo
    echo "Fix: draw controls and symbols with fUi (lib/fui, fuiscene, fuiapp host;"
    echo "status symbols with fui.ds_symbol). A missing element belongs in Firn"
    echo "lib/fui, pinned through firn.toolchain. A rightly raw file or function"
    echo "goes into ALLOWED_RAW / EXCEPTIONS_LIB above, with its reason."
    summary_emit 0 "$failures"
    exit 1
fi

echo "  $(echo "$FILES" | wc -l) files checked"
echo "  0 raw control drawing, uikit.uidraw users $(echo $KNOWN_UIDRAW | wc -w) (known, only shrink)"
echo "  hdraw.fi and kernel/ui/wm.fi draw through fUi"
summary_emit "$CHECK_COUNT" 0
