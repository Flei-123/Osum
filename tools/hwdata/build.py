#!/usr/bin/env python3
import os
import sys

PCI_CAP = 700000
USB_CAP = 400000
SPLIT_AT = "# List of known device classes"


def read_keep(path):
    sets = {}
    for line in open(path, encoding="utf-8"):
        parts = line.split()
        if parts:
            sets[parts[0]] = set(parts[1:])
    return sets


def vendor_of(line):
    return line[:4].lower()


def reduce_ids(text, devices, subsystems, class_prefix):
    out = []
    keep_dev = False
    keep_sub = False
    in_classes = False
    for line in text.splitlines():
        if not line.strip():
            continue
        if line.startswith("#"):
            if line.startswith(SPLIT_AT):
                in_classes = True
            if not in_classes and out and not out[-1].startswith("#"):
                continue
            if len(out) < 60 or in_classes:
                out.append(line)
            continue
        if line.startswith(class_prefix + " "):
            in_classes = True
            out.append(line)
            continue
        if in_classes:
            if line.startswith("\t") and not line.startswith("\t\t"):
                out.append(line)
            elif not line.startswith("\t"):
                out.append(line)
            continue
        if not line.startswith("\t"):
            keep_dev = vendor_of(line) in devices
            keep_sub = vendor_of(line) in subsystems
            out.append(line)
            continue
        if line.startswith("\t\t"):
            if keep_sub:
                out.append(line)
            continue
        if keep_dev:
            out.append(line)
    return "\n".join(out) + "\n"


def merge_local(text, local):
    vendors = {}
    for line in local.splitlines():
        if line and not line.startswith("\t"):
            vendors[line[:4].lower()] = [line]
            current = vendors[line[:4].lower()]
        elif line:
            current.append(line)
    lines = text.splitlines()
    first_class = next(i for i, l in enumerate(lines) if l.startswith("C "))
    start = next(i for i, l in enumerate(lines) if l and l[0] in "0123456789abcdef")
    head, body, tail = lines[:start], lines[start:first_class], lines[first_class:]
    blocks = []
    for line in body:
        if line.startswith("\t"):
            blocks[-1].append(line)
        else:
            blocks.append([line])
    have = {b[0][:4].lower() for b in blocks}
    for vid, block in vendors.items():
        if vid not in have:
            blocks.append(block)
    blocks.sort(key=lambda b: b[0][:4].lower())
    flat = [l for b in blocks for l in b]
    return "\n".join(head + flat + tail) + "\n"


def read_text(path):
    lines = []
    for raw in open(path, "rb").read().split(b"\n"):
        try:
            lines.append(raw.decode("utf-8"))
        except UnicodeDecodeError:
            lines.append(raw.decode("latin-1"))
    return "\n".join(lines)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    here = os.path.dirname(os.path.abspath(__file__))
    keep = read_keep(os.path.join(here, "keep.txt"))
    pci = read_text(os.path.join(src, "pci.ids"))
    usb = read_text(os.path.join(src, "usb.ids"))
    local = open(os.path.join(here, "local.pci"), encoding="utf-8").read()
    pci_out = merge_local(reduce_ids(pci, keep["pci-devices"], keep["pci-subsystems"], "C"), local)
    usb_out = reduce_ids(usb, keep["usb-devices"], set(), "C")
    if len(pci_out) > PCI_CAP or len(usb_out) > USB_CAP:
        sys.exit("reduced database too large: pci %d usb %d" % (len(pci_out), len(usb_out)))
    open(os.path.join(dst, "pci.ids"), "w", encoding="utf-8", newline="\n").write(pci_out)
    open(os.path.join(dst, "usb.ids"), "w", encoding="utf-8", newline="\n").write(usb_out)
    print("pci.ids %d bytes, usb.ids %d bytes" % (len(pci_out), len(usb_out)))


main()
