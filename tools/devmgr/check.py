#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

CL_NET = 0
CL_DISPLAY = 2
CL_INPUT = 4
CL_BATTERY = 7
CLASS_COUNT = 10


def verdict(name, cond, note=""):
    print("CHECK %s %s %s" % (name, "ok" if cond else "fail", note))


def lines(serial):
    return [m.group(1).strip() for m in re.finditer(r"devmgr: ([^\r\n]*)", serial)]


def class_counts(evs):
    return [(int(m.group(1)), int(m.group(2))) for m in (re.match(r"class (\d+) count=(\d+)", e) for e in evs) if m]


def rows(evs):
    out = []
    for e in evs:
        m = re.match(r"row r=(\d+) class=(\d+) name=(.*?) ids=(\S+) drv=(\S+) src=(\d+) status=(\d+)", e)
        if m:
            out.append({"class": int(m.group(2)), "name": m.group(3), "ids": m.group(4), "drv": m.group(5), "src": int(m.group(6)), "status": int(m.group(7))})
    return out


def last_rows(evs, ids):
    found = [r for r in rows(evs) if r["ids"] == ids]
    return found[-1] if found else None


def input_counts(evs):
    return [n for c, n in class_counts(evs) if c == CL_INPUT]


def common(evs):
    counts = class_counts(evs)
    verdict("ready_line", "ready" in evs)
    verdict("no_surface_absent", "no surface" not in evs)
    verdict("classes_listed", len({c for c, _ in counts}) == CLASS_COUNT, str(counts[:CLASS_COUNT]))
    verdict("battery_hidden", all(n == 0 for c, n in counts if c == CL_BATTERY))
    verdict("net_row_present", any(r["class"] == CL_NET and r["ids"] == "8086:100e" for r in rows(evs)))


def name_of(evs, ids):
    r = last_rows(evs, ids)
    return r["name"] if r else None


def after(evs, marker, wanted):
    return any(e == marker and wanted in evs[i + 1 : i + 14] for i, e in enumerate(evs))


def listing_blocks(evs):
    blocks = []
    for i, e in enumerate(evs):
        if e == "sel none" and i + 1 < len(evs) and evs[i + 1].startswith("class "):
            block = []
            for x in evs[i + 1 :]:
                if x.startswith("title="):
                    break
                m = re.match(r"row r=\d+ class=\d+ name=.*? ids=(\S+) ", x)
                if m:
                    block.append(m.group(1))
            blocks.append(block)
    return blocks


def names_checks(evs, unknown_prefix):
    verdict("name_e1000_from_database", name_of(evs, "8086:100e") == "82540EM Gigabit Ethernet Controller", str(name_of(evs, "8086:100e")))
    verdict("name_vga_from_database", name_of(evs, "1234:1111") == "QEMU Standard VGA", str(name_of(evs, "1234:1111")))
    vga = last_rows(evs, "1234:1111")
    verdict("vga_in_display_class", vga is not None and vga["class"] == CL_DISPLAY, str(vga))
    verdict("unknown_device_named", (name_of(evs, "1234:11e8") or "").startswith(unknown_prefix + " (1234:11e8)"), str(name_of(evs, "1234:11e8")))


def scene_main(evs):
    common(evs)
    names_checks(evs, "Unknown device")
    verdict("detail_vendor", "detail Manufacturer: Intel Corporation" in evs, str([e for e in evs if e.startswith("detail Manu")]))
    verdict("detail_class", "detail Class: Ethernet controller" in evs, str([e for e in evs if e.startswith("detail Class")]))
    verdict("detail_location", any(e.startswith("detail Location: PCI slot ") for e in evs))
    verdict("builtin_buttons_disabled", after(evs, "sel 8086:100e", "buttons bind=0 release=0 store=0"))
    verdict("select_unknown_acpi", "sel QEMU0002" in evs)
    verdict("unbound_buttons_enabled", after(evs, "sel QEMU0002", "buttons bind=1 release=0 store=1"))
    verdict("select_edu", "sel 1234:11e8" in evs)
    verdict("store_buttons_release", after(evs, "sel 1234:11e8", "buttons bind=0 release=1 store=0"))
    verdict("release_ok", "action release result=0" in evs, str([e for e in evs if e.startswith("action")]))
    verdict("released_buttons_bind", after(evs, "action release result=0", "buttons bind=1 release=0 store=1"))
    verdict("bind_ok", "action bind result=0" in evs, str([e for e in evs if e.startswith("action")]))
    edu = last_rows(evs, "1234:11e8")
    verdict("edu_bound_from_store", edu is not None and edu["src"] == 2 and edu["drv"] != "none", str(edu))
    verdict("bound_buttons_release", after(evs, "action bind result=0", "buttons bind=0 release=1 store=0"))
    e1000 = last_rows(evs, "8086:100e")
    verdict("builtin_unchanged", e1000 is not None and e1000["src"] == 1 and e1000["drv"] == "e1000", str(e1000))
    blocks = listing_blocks(evs)
    verdict("collapse_hides_children", len(blocks) >= 2 and len(blocks[0]) < len(blocks[-1]), str([len(b) for b in blocks]))
    verdict("expand_shows_children", len(blocks) >= 2 and set(blocks[0]) < set(blocks[-1]), str([len(b) for b in blocks]))


def scene_hot(evs):
    common(evs)
    series = input_counts(evs)
    verdict("hot_plug_row_added", len(series) >= 2 and max(series) > series[0], str(series))
    verdict("hot_unplug_reported", sum(1 for e in evs if e.startswith("changed devices=")) >= 2, str([e for e in evs if e.startswith("changed")]))


def scene_de(evs):
    common(evs)
    names_checks(evs, "Unbekanntes Ger\u00e4t")
    verdict("de_class_text", any(e.startswith("class 0 ") and e.endswith("text=Netzwerk") for e in evs))
    verdict("de_unknown_class_text", any(e.startswith("class 9 ") and e.endswith("text=Unbekannte Ger\u00e4te") for e in evs))
    verdict("de_title", "title=Ger\u00e4te-Manager" in evs or "title=Ger\u00c3\u00a4te-Manager" in evs, str([e for e in evs if e.startswith("title=")]))


def main():
    serial = open(sys.argv[2], "rb").read().decode("utf-8", "replace")
    evs = lines(serial)
    {"main": scene_main, "hot": scene_hot, "de": scene_de}[sys.argv[1]](evs)


main()
