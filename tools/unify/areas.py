"""Registry of "second way" metrics: one row per place where osum does something outside its one
central system (fUi in firn/lib/fui for all UI). Target of every row is 0; the ratchet only lets
the numbers shrink. A new metric is a new row here, never a special case in count.py.

Kinds:
  files           tracked files under `paths`
  lines           total lines of the tracked files under `paths`
  matching_files  files whose text matches `pattern` (and does NOT match `absent`, if set)
  matches         occurrences of `pattern`

Each row carries `sample`: a planted violation (path, text) that must count >= 1 (counter-proof).
A row with `guard` also blocks a branch that adds more of it than it removes (`count.py --diff`, run by tools/qa/gates.sh);
the text says what to write instead.
"""

from dataclasses import dataclass

# Every osum-side UI layer. Boss rule 09.12.2026: all UI goes through fUi; these are legacy.
OSUM_UI_LAYERS = (
    "kernel/user/uikit/*.fi", "kernel/user/uikit.fi",
    "kernel/user/uitheme/*.fi", "kernel/user/uitheme.fi",
    "kernel/user/fuiscene/*.fi", "kernel/user/fuiscene.fi",
    "kernel/user/fuiapp/*.fi", "kernel/user/fuiapp.fi",
    "kernel/user/fuied.fi", "kernel/user/fuib.fi",
    "kernel/user/bridgegui/*.fi", "kernel/user/bridgegui.fi",
)
OSUM_UI_MODULES = "uikit|uitheme|fuiscene|fuiapp|fuied|fuib|bridgegui|uiscale"
UI_CODE = ("kernel/user/*.fi", "kernel/ui/*.fi")
FIRN_SOURCES = ("kernel/*.fi", "lib/*.fi", "pakete/*.fi")
TOOL_SCRIPTS = ("tools/*.sh", "tools/*.py")
# Steps for tools/design/drive.py: script files, here-documents, echo and printf lines of the gates.
DRIVE_SCRIPTS = ("tools/*.sh", "tools/*.txt", "tools/*.dreh")
DRIVE_LINE = r"(?:^|\becho\s+[\"']|\bprintf\s+[\"']|\\n)\s*"
# Same colour literal shape as tools/palette/ratchet.py (0xRRGGBB / 0xAARRGGBB with 00/FF alpha).
# 0xFFFFFFxx is skipped there too: it is the u32 all-ones sentinel / 32-bit mask, not a colour.
COLOUR_LITERAL = r"(?<![&] )(?<!&)\b0x(?![Ff]{6}[0-9A-Fa-f]{2}\b)(?:00|FF|ff)?[0-9A-Fa-f]{6}\b"


@dataclass(frozen=True)
class Metric:
    area: str
    key: str
    kind: str
    paths: tuple
    sample: tuple
    doc: str
    pattern: str = ""
    absent: str = ""
    exclude: tuple = ()
    guard: str = ""


METRICS = (
    Metric("ui-layers", "ui_layer_lines", "lines", OSUM_UI_LAYERS,
           ("kernel/user/uikit/probe.fi", "fn probe() {\n}\n"),
           "lines in osum UI layers (uikit, uitheme, fuiscene, fuiapp, fuied, fuib, bridgegui)"),
    Metric("ui-layers", "ui_layer_importers", "matching_files", FIRN_SOURCES,
           ("kernel/user/probe.fi", "import uikit.uidraw\n"),
           "files outside the layers that import an osum UI layer",
           pattern=r"^\s*import\s+(?:[a-z_]+\.)*(?:%s)\b" % OSUM_UI_MODULES, exclude=OSUM_UI_LAYERS),
    Metric("ui-layers", "ui_kernel_lines", "lines", ("kernel/ui/*.fi",),
           ("kernel/ui/probe.fi", "fn paint() {\n}\n"),
           "GUI lines inside the kernel (window server, kgui) instead of fUi in ring 3"),
    Metric("ui-layers", "ui_local_fui_modules", "files", ("lib/fui/*.fi",),
           ("lib/fui/probe.fi", "fn x() {\n}\n"),
           "osum-local lib/fui modules (belong upstream in firn/lib/fui)"),
    Metric("ui-checks", "ui_fui_import_bans", "matching_files", TOOL_SCRIPTS,
           ("tools/probe/lint.sh", "grep -aE '^import fui\\.' \"$f\"\n"),
           "lint scripts that forbid `import fui.*` (old rule 'only wlib paints'; invert)",
           pattern=r"\^import fui\\+\.", exclude=("tools/unify/*",)),
    Metric("colours", "colour_literals", "matches", UI_CODE,
           ("kernel/user/probe.fi", "let c: u32 = 0xFF202020\n"),
           "hex colour literals in UI code (roles come from the fUi theme)",
           pattern=COLOUR_LITERAL, exclude=("kernel/user/uitheme/thdark.fi",)),
    Metric("shape", "radius_literals", "matches", UI_CODE,
           ("kernel/user/probe.fi", "let r: u64 = uitheme.radius_scaled(12)\n"),
           "literal corner radii (radius_scaled(N), rrect(.., N, ..), RADIUS consts)",
           pattern=(r"radius_scaled\(\s*\d+|\b(?:rrect|rframe|rring)\([^)\n]*,\s*\d+\s*,"
                    r"|const [A-Z0-9_]*(?:RADIUS|CORNER_R)[A-Z0-9_]*\s*:\s*\w+\s*=\s*\d+")),
    Metric("shape", "focus_ring_painters", "matches", ("kernel/user/*.fi",),
           ("kernel/user/probe.fi", "fn ring() {\n    fuib.ring(x, y, w, h, 3)\n}\n"),
           "own focus/selection ring painters instead of fUi (render.focus_ring_around)",
           pattern=r"\bfocus_ring_at\(|\bround_ring\(|\bcv_ring\(|\bfuib\.ring\(|\brring\("),
    Metric("spacing-type", "spacing_consts", "matches", UI_CODE,
           ("kernel/user/probe.fi", "const ROW_PAD: u64 = 6\n"),
           "private PAD/GAP/MARGIN/INSET constants instead of fUi spacing tokens",
           pattern=r"const [A-Z0-9_]*(?:PAD|GAP|MARGIN|SPACING|INSET)[A-Z0-9_]*\s*:\s*\w+\s*=\s*\d+"),
    Metric("spacing-type", "font_size_consts", "matches", UI_CODE,
           ("kernel/user/probe.fi", "const FONT_PX: u64 = 15\n"),
           "private font size constants instead of fUi type tokens",
           pattern=r"const [A-Z0-9_]*(?:FONT|TEXT|TXT|GLYPH)_?(?:PX|SIZE|H|PT|HEIGHT)[A-Z0-9_]*\s*:\s*\w+\s*=\s*\d+"),
    Metric("scale", "scale_fn_defs", "matches", UI_CODE + ("kernel/gfx/*.fi",),
           ("kernel/user/probe.fi", "fn win_scale_pct(i: u64) -> u64 {\n}\n"),
           "own scale/DPI helper definitions (one scale source in fUi)",
           pattern=r"^(?:pub )?fn (?:[a-z_0-9]*_)?(?:scale|scale_pct|px_ui|dpi|ui_scale)(?:_[a-z_0-9]*)?\("),
    Metric("popups", "popup_painters", "matches", UI_CODE,
           ("kernel/user/probe.fi", "fn toast_draw(x: u64) {\n}\n"),
           "own toast/popup/flyout/plate/tooltip functions outside fUi",
           pattern=r"^(?:pub )?fn [a-z_0-9]*(?:toast|popup|flyout|plate|tooltip)[a-z_0-9]*\("),
    Metric("strings", "ui_string_literals", "matches", ("kernel/user/*.fi",),
           ("kernel/user/probe.fi", 'var t: [u8; 12] = "Open file\\0"\n'),
           "capitalised multi-word byte strings in programs (UI text outside locale/)",
           pattern=r'\[u8; \d+\] = "[A-Z][a-z]+ [a-z]+[^"\n]*\\0"'),
    Metric("settings", "config_parsers", "matches", FIRN_SOURCES,
           ("kernel/user/probe.fi", "fn parse_line(p: u64) {\n}\n"),
           "private config parser functions (one settings store + parser)",
           pattern=(r"^(?:pub )?fn (?:parse_(?:line|conf|kv|config|key|value|cfg)|read_conf|load_conf"
                    r"|conf_get|cfg_get|kv_get|get_key|read_key|conf_line)[a-z_]*\(")),
    Metric("logging", "log_private_helpers", "matching_files", ("kernel/*.fi",),
           ("kernel/user/probe.fi", "fn say(p: u64) {\n}\n"),
           "files with their own say/note/trace/log helper (one log API)",
           pattern=r"^(?:pub )?fn (?:say|note|trace|log|dbg|debug|logf)\("),
    Metric("ipc", "ipc_side_bus_importers", "matching_files", ("kernel/*.fi",),
           ("kernel/user/probe.fi", "import xrbus\n"),
           "files importing a side bus (rpc, xrbus, resetbus) next to orientbus",
           pattern=r"^\s*import\s+(?:rpc|rpcc|rpcd|xrbus|resetbus)\b"),
    Metric("drivers", "drv_direct_init_imports", "matches", ("kernel/init/*.fi", "kernel/kmain.fi"),
           ("kernel/init/probe.fi", "import drv.net.e1000\n"),
           "drivers imported straight into init stages instead of a driver registry",
           pattern=r"^\s*import\s+drv\."),
    Metric("harness", "gate_raw_qemu", "matching_files", TOOL_SCRIPTS,
           ("tools/probe/run.sh", "qemu-system-x86_64 -m 512\n"),
           "tool scripts starting QEMU themselves instead of tools/lib/qemu.sh",
           pattern=r"qemu-system-(?:x86_64|aarch64)", absent=r"lib/qemu\.sh", exclude=("tools/lib/qemu.sh",)),
    Metric("harness", "gate_private_summary", "matching_files", ("tools/*.sh",),
           ("tools/probe/run.sh", "ok() { pass=$((pass + 1)); }\n"),
           "gate scripts with private ok()/bad() counters instead of tools/lib/summary.sh",
           pattern=r"^(?:ok|bad|fail|pass)\(\)", absent=r"summary\.sh", exclude=("tools/lib/summary.sh",)),
    Metric("harness", "gate_click_by_position", "matches", DRIVE_SCRIPTS,
           ("tools/probe/script.txt", "klick 24,780\n"),
           "driving steps that click a fixed position (every new look breaks them)",
           pattern=DRIVE_LINE + r"(?:klick|doppel|rklick|halte)\s+\d+\s*,\s*\d+",
           exclude=("tools/unify/*",),
           guard="click by name: `klickauf <name>` finds the element where the program reports it (tools/design/drive.py)"),
    Metric("harness", "gate_long_fixed_wait", "matches", DRIVE_SCRIPTS,
           ("tools/probe/script.txt", "warte 8\n"),
           "driving steps that sleep 3 s or longer without a reason",
           pattern=DRIVE_LINE + r"warte\s+(?:[3-9]|\d\d+)(?:\.\d+)?\s*(?:$|[\"'\\])",
           exclude=("tools/unify/*",),
           guard="wait for the event: `warteauf <regex> || <deadline>` or `marke` + `warteneu`; if time itself has to pass, say why: "
                 "`warte 12 the lock timer is 10 s`"),
    # hv and smp measure TCG itself, ahci repeats its KVM run under TCG on purpose.
    Metric("harness", "gate_forced_tcg", "matches", TOOL_SCRIPTS,
           ("tools/probe/run.sh", "qemu-system-x86_64 -accel tcg -m 512\n"),
           "QEMU commands that emulate even where KVM would check the same",
           pattern=r"^(?![ \t]*#).*qemu-system\S*.*?-accel[\"', =]+tcg",
           exclude=("tools/unify/*", "tools/hv/*", "tools/smp/*", "tools/ahci/*", "tools/lib/qemu.sh"),
           guard="source tools/lib/qemu.sh and start $QEMU_X86; a measured reason to emulate goes into tools/lib/accel-ausnahmen.txt"),
    Metric("build", "build_raw_firnc", "matching_files", ("tools/*.sh",),
           ("tools/probe/build.sh", "$FIRNC -c x.fi -o x.o\n"),
           "scripts calling firnc without tools/lib/firnenv.sh",
           pattern=r"\$FIRNC|\bfirnc ", absent=r"firnenv\.sh", exclude=("tools/lib/firnenv.sh",)),
)
