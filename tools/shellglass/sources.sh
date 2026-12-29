#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Static half of the shellglass gate: every shell surface takes its ground from the stylesheet. $1 = tree to read.
set -uo pipefail
cd "${1:?tree}/kernel/user" || exit 2
red=0
say() { printf '  own look: %s\n' "$1"; red=1; }
forbid() { # <description> <pattern> <files...>
    local what=$1 pattern=$2 hits
    shift 2
    hits=$(grep -anE "$pattern" "$@" 2>/dev/null)
    [ -z "$hits" ] || say "$what: $(printf '%s' "$hits" | head -2 | tr '\n' ' ')"
}
need() { # <file> <text>
    grep -aqF "$2" "$1" || say "$1 lacks '$2'"
}

forbid "a second pane colour for panels" '^\.popup[^{]*\{[^}]*background' fuiscene/page/dark*.fss fuiscene/page/light*.fss
need fuiscene/page/pagesheet.fi 'add_panel_floor(theme_at, theme_end)'
need fuiscene/page/glass.fss '.popup { border-radius: 18px; overflow: hidden; background: var(--pane);'
forbid "a theme colour as bar highlight" 'C_BUTTON_HOVER|T_BTNDN|mix\(.*T_BTNHI' taskbar/tbhpaint.fi taskbar/tbhstep.fi taskbar/paint/*.fi
forbid "an opaque window plate beside the pane" 'uisurface\.paint_window' $(grep -rl 'uisurface' --include=*.fi . | grep -v 'fuiscene/page/pageshell.fi')
# panes: the start menu, calendar, notifications, tray and on-screen display (glass inside as well as around)
PANES="calpop.fi barpop.fi osdcard.fi traypop.fi launcher.fi launcher/*.fi notify/*.fi"
forbid "a theme plate inside a pane" 'uisurface\.paint(_on|_scene|_filled)?\(' $PANES
forbid "a theme colour for words or grounds in a pane" \
    'uitheme\.theme\(uitheme\.(T_FG|T_DIM|T_BG|T_PANEL|T_MENU|T_BTN|T_BTNHI|T_BTNDN|T_ENTRY|T_LINE|C_TEXT|C_TEXT_MUTED|C_PANEL_BG)\)' $PANES
need fuiscene/page/pageshell.fi 'panetone.wear()'
need fuiscene/page/panetone.fi 'pagesheet.with_forms()'
need fuiscene/page/glass.fss '.plate {'
forbid "a theme colour under a desktop widget" 'C_PANEL_BG' widgetboard.fi
forbid "a hand-made contrast box behind bar text" 'text_mit_schild|badge_color' taskbar/*.fi taskbar/paint/*.fi
for f in calpop.fi traypop.fi launcher/lntiles.fi fuiscene/page/pageframe.fi; do need "$f" 'pageshell.dress()'; done
for f in barpop.fi osdcard.fi notify/notecard.fi; do need "$f" 'pageshell.paint_window()'; done
need fuiscene/fsplate.fi 'pageshell.paint_pane(w, h)'
exit $red
