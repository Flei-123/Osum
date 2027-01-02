#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only

import os
import sys
import xml.etree.ElementTree as ET

WAYLAND_XML = "/usr/share/wayland/wayland.xml"
XDG_XML = "/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml"
VIEWPORTER_XML = "/usr/share/wayland-protocols/stable/viewporter/viewporter.xml"
DECORATION_XML = "/usr/share/wayland-protocols/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml"
TEXT_INPUT_XML = "/usr/share/wayland-protocols/unstable/text-input/text-input-unstable-v1.xml"
CURSOR_SHAPE_XML = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "wayland", "cursor-shape-v1.xml")
KDE_DECORATION_XML = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "wayland", "server-decoration.xml")
LINUX_DMABUF_XML = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "wayland", "linux-dmabuf-unstable-v1.xml")
PROTOCOLS = "/usr/share/wayland-protocols/"
XDG_OUTPUT_XML = PROTOCOLS + "unstable/xdg-output/xdg-output-unstable-v1.xml"
PRESENTATION_XML = PROTOCOLS + "stable/presentation-time/presentation-time.xml"
ACTIVATION_XML = PROTOCOLS + "staging/xdg-activation/xdg-activation-v1.xml"
PRIMARY_XML = PROTOCOLS + "unstable/primary-selection/primary-selection-unstable-v1.xml"
TEXT_INPUT_V3_XML = PROTOCOLS + "unstable/text-input/text-input-unstable-v3.xml"
FRACTIONAL_XML = PROTOCOLS + "staging/fractional-scale/fractional-scale-v1.xml"
IDLE_INHIBIT_XML = PROTOCOLS + "unstable/idle-inhibit/idle-inhibit-unstable-v1.xml"
TEST_CONTROL_XML = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "wayland", "osum-test-control-v1.xml")
# Read after the older protocols, so their interface numbers stay what they were.
LATER_XML = (XDG_OUTPUT_XML, PRESENTATION_XML, ACTIVATION_XML, PRIMARY_XML, TEXT_INPUT_V3_XML, FRACTIONAL_XML,
             IDLE_INHIBIT_XML, TEST_CONTROL_XML)

LIMIT = [
    "wl_display", "wl_registry", "wl_callback", "wl_compositor",
    "wl_shm", "wl_shm_pool", "wl_buffer", "wl_surface",
    "wl_seat", "wl_keyboard", "wl_pointer", "wl_output", "wl_region",
    "xdg_wm_base", "xdg_surface", "xdg_toplevel",
    "wl_data_device_manager", "wl_data_device", "wl_data_source",
    "wl_data_offer",
    "wl_subcompositor", "wl_subsurface",
    "wp_viewporter", "wp_viewport",
    "zxdg_decoration_manager_v1", "zxdg_toplevel_decoration_v1",
    "xdg_positioner", "xdg_popup", "wl_touch",
    "org_kde_kwin_server_decoration_manager", "org_kde_kwin_server_decoration",
    "zwp_text_input_manager_v1", "zwp_text_input_v1",
    "wp_cursor_shape_manager_v1", "wp_cursor_shape_device_v1",
    "zwp_linux_dmabuf_v1", "zwp_linux_buffer_params_v1", "zwp_linux_dmabuf_feedback_v1",
    "zxdg_output_manager_v1", "zxdg_output_v1",
    "wp_presentation", "wp_presentation_feedback",
    "xdg_activation_v1", "xdg_activation_token_v1",
    "zwp_primary_selection_device_manager_v1", "zwp_primary_selection_device_v1",
    "zwp_primary_selection_offer_v1", "zwp_primary_selection_source_v1",
    "zwp_text_input_manager_v3", "zwp_text_input_v3",
    "wp_fractional_scale_manager_v1", "wp_fractional_scale_v1",
    "zwp_idle_inhibit_manager_v1", "zwp_idle_inhibitor_v1",
    "osum_test_control_v1",
]

VERSION = {
    "wl_compositor": 4,
    "wl_shm": 1,
    "wl_seat": 5,
    "wl_data_device_manager": 3,
    "wl_output": 4,
    "wl_subcompositor": 1,
    "xdg_wm_base": 3,
    "wp_viewporter": 1,
    "zxdg_decoration_manager_v1": 1,
    "org_kde_kwin_server_decoration_manager": 1,
    "zwp_text_input_manager_v1": 1,
    "wp_cursor_shape_manager_v1": 2,
    "zwp_linux_dmabuf_v1": 4,
    # Version 2 closes each xdg_output with its own done event; 3 would couple it to wl_output.done.
    "zxdg_output_manager_v1": 2,
}

ARGCODE = {
    "int": 1, "uint": 2, "fixed": 3, "string": 4, "object": 5,
    "new_id": 6, "array": 7, "fd": 8,
}


def firn_name(s):
    return s.upper()


def load(path):
    return ET.parse(path).getroot()

# name_at is one if-chain per interface; chunks keep each generated file under the 2000-line gate
NAME_CHUNK = 16


def name_len_fn():
    out = [
        "fn name_len(iface: u64) -> u64 {",
    ]
    for name in LIMIT:
        out.append("    if iface == wlproto.IF_%s {" % firn_name(name))
        out.append("        return %d" % len(name))
        out.append("    }")
    out += ["    return 0", "}"]
    return out


def name_at_fn(names):
    out = ["fn name_at(iface: u64, i: u64) -> u64 {"]
    for name in names:
        out.append("    if iface == wlproto.IF_%s {" % firn_name(name))
        for k, ch in enumerate(name):
            out.append("        if i == %d {" % k)
            out.append("            return %d // '%s'" % (ord(ch), ch))
            out.append("        }")
        out.append("        return 0")
        out.append("    }")
    out += ["    return 0", "}"]
    return out


def name_chunks():
    return [LIMIT[at:at + NAME_CHUNK] for at in range(0, len(LIMIT), NAME_CHUNK)]


def chunk_parts():
    return ["name" + chr(ord("a") + i) for i in range(len(name_chunks()))]


def dispatch_fn():
    chunks, parts = name_chunks(), chunk_parts()
    out = ["fn name_at(iface: u64, i: u64) -> u64 {"]
    for following, part in zip(chunks[1:], parts):
        out += ["    if iface < wlproto.IF_%s {" % firn_name(following[0]),
                "        return wlproto%s.name_at(iface, i)" % part,
                "    }"]
    return out + ["    return wlproto%s.name_at(iface, i)" % parts[-1], "}"]


def name_part(part):
    """Source of one name module: `name` (dispatcher) or `namea`, `nameb`, ... (the chunks)."""
    head = ["// SPDX-License-Identifier: GPL-2.0-only",
            "// kernel/user/wlproto/wlproto%s.fi -- GENERATED by tools/wayland/gen.py %s." % (part, part),
            "", "profile kernel", "", "import wlproto"]
    if part == "name":
        head += ["import wlproto.wlproto%s" % p for p in chunk_parts()]
        body = name_len_fn() + [""] + dispatch_fn()
    else:
        body = name_at_fn(name_chunks()[chunk_parts().index(part)])
    return "\n".join(head + [""] + body) + "\n"


def main(part=""):
    if part == "parts":
        print(" ".join(["name"] + chunk_parts()))
        return 0
    if part:
        sys.stdout.write(name_part(part))
        return 0
    out = []
    w = out.append

    w("// SPDX-License-Identifier: GPL-2.0-only")
    w("// kernel/user/wlproto.fi -- GENERATED by tools/wayland/gen.py.")
    w("//")
    w("// DO NOT EDIT BY HAND. The sources are the official")
    w("// protocol files:")
    w("//   %s" % WAYLAND_XML)
    w("//   %s" % XDG_XML)
    w("//   %s" % VIEWPORTER_XML)
    w("//   %s" % DECORATION_XML)
    w("//   %s" % TEXT_INPUT_XML)
    w("//   assets/wayland/server-decoration.xml")
    w("//   assets/wayland/cursor-shape-v1.xml")
    w("//   assets/wayland/linux-dmabuf-unstable-v1.xml")
    for path in LATER_XML:
        w("//   %s" % path)
    w("//")
    w("// Regenerate:  ./tools/wayland/gen.py > kernel/user/wlproto.fi")
    w("// Interface names live in kernel/user/wlproto/ (gen.py parts lists them).")
    w("//")
    w("// This is DATA, not logic: the interface numbers, the request")
    w("// signatures (how the server measures a packet) and the opcodes of")
    w("// the events this server really sends. The logic lives in")
    w("// kernel/user/wayd.fi.")
    w("")
    w("profile kernel")
    w("")

    roots = [load(WAYLAND_XML), load(XDG_XML), load(VIEWPORTER_XML), load(DECORATION_XML), load(TEXT_INPUT_XML), load(KDE_DECORATION_XML), load(CURSOR_SHAPE_XML), load(LINUX_DMABUF_XML)]
    roots += [load(path) for path in LATER_XML]
    ifaces = {}
    for r in roots:
        for i in r.findall("interface"):
            ifaces[i.get("name")] = i

    missing = [n for n in LIMIT if n not in ifaces]
    if missing:
        sys.stderr.write("missing interfaces: %s\n" % missing)
        return 1

    exports = []
    body = []

    body.append("// ------------------------------------- the interfaces")
    body.append("//")
    body.append("// Our own numbering. On the wire interfaces appear")
    body.append("// as STRINGS (wl_registry.bind); the server resolves")
    body.append("// them once and then works with these numbers.")
    body.append("//")
    for n, name in enumerate(LIMIT):
        c = "IF_" + firn_name(name)
        body.append("const %s: u64 = %d" % (c, n))
        exports.append(c)
    body.append("const IF_COUNT: u64 = %d" % len(LIMIT))
    body.append("const IF_NONE: u64 = %d" % len(LIMIT))
    exports += ["IF_COUNT", "IF_NONE"]
    body.append("")

    body.append("// The version this server offers. Claiming more than")
    body.append("// is built is the one lie a client does not survive.")
    body.append("//")
    body.append("fn version_of(iface: u64) -> u64 {")
    for name in LIMIT:
        if name in VERSION:
            body.append("    if iface == IF_%s {" % firn_name(name))
            body.append("        return %d" % VERSION[name])
            body.append("    }")
    body.append("    return 1")
    body.append("}")
    exports.append("version_of")
    body.append("")

    body.append("// ----------------------------------------- the requests")
    body.append("//")
    body.append("// Per interface and opcode: how many arguments, and")
    body.append("// whether one is a DESCRIPTOR (it then does not travel")
    body.append("// in the stream but beside it as SCM_RIGHTS).")
    for name in LIMIT:
        el = ifaces[name]
        for op, req in enumerate(el.findall("request")):
            c = "RQ_%s_%s" % (firn_name(name), firn_name(req.get("name")))
            body.append("const %s: u64 = %d" % (c, op))
            exports.append(c)
    body.append("")

    body.append("// Does this request carry a descriptor?")
    body.append("fn req_has_fd(iface: u64, op: u64) -> bool {")
    any_fd = False
    for name in LIMIT:
        el = ifaces[name]
        for op, req in enumerate(el.findall("request")):
            if any(a.get("type") == "fd" for a in req.findall("arg")):
                any_fd = True
                body.append("    if iface == IF_%s && op == %d {"
                            % (firn_name(name), op))
                body.append("        return true // %s.%s"
                            % (name, req.get("name")))
                body.append("    }")
    if not any_fd:
        body.append("    // keine")
    body.append("    return false")
    body.append("}")
    exports.append("req_has_fd")
    body.append("")

    body.append("// How many requests does this interface know? An")
    body.append("// opcode above that is a protocol error -- and that is")
    body.append("// the counter-proof 'wrong opcode packet'.")
    body.append("fn req_count(iface: u64) -> u64 {")
    for name in LIMIT:
        body.append("    if iface == IF_%s {" % firn_name(name))
        body.append("        return %d" % len(ifaces[name].findall("request")))
        body.append("    }")
    body.append("    return 0")
    body.append("}")
    exports.append("req_count")
    body.append("")

    body.append("// --------------------------------------- the events")
    for name in LIMIT:
        el = ifaces[name]
        for op, ev in enumerate(el.findall("event")):
            c = "EV_%s_%s" % (firn_name(name), firn_name(ev.get("name")))
            body.append("const %s: u64 = %d" % (c, op))
            exports.append(c)
    body.append("")

    body.append("// ----------------------------------------- the errors")
    body.append("// wl_display.error names a code and the client")
    body.append("// prints it. Wrong numbers here mean wrong")
    body.append("// error messages there.")
    for name in LIMIT:
        el = ifaces[name]
        for en in el.findall("enum"):
            if en.get("name") != "error":
                continue
            for e in en.findall("entry"):
                c = "ERR_%s_%s" % (firn_name(name),
                                   firn_name(e.get("name")))
                body.append("const %s: u64 = %s" % (c, e.get("value")))
                exports.append(c)
    body.append("")

    w("export {")
    line = "   "
    for e in exports:
        if len(line) + len(e) + 2 > 76:
            w(line.rstrip())
            line = "   "
        line += " %s," % e
    w(line.rstrip().rstrip(","))
    w("}")
    w("")
    out.extend(body)

    keep = ("// SPDX", "// kernel/user/wlproto.fi", "// Regenerate", "// ------")
    out = [ln for ln in out if "the errors" not in ln]
    out = [ln for ln in out if not ln.lstrip().startswith("//") or ln.startswith(keep)]
    sys.stdout.write("\n".join(out).rstrip("\n") + "\n")
    sys.stderr.write("wlproto.fi: %d interfaces, %d constants\n"
                     % (len(LIMIT), len(exports)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else ""))
