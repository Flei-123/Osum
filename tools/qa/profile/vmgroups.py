#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Static grouping of the VM gates: which of them could share one kernel and one boot (see README.md)."""
import collections
import glob
import json
import re
import sys

# trait -> pattern in the gate script. The first group needs a guest of its own, the second only other hardware.
ALONE = {
    "kernel-mutant": r"mutant|OSUM_TREE|sed[^\n]*kernel/",
    "crash-or-damage": r"power.?cut|corrupt|dd of=|trunc",
    "install-or-firmware": r"instgui|/bin/install\b|installer|stick-img|-cdrom|OVMF",
    "kernel-build-switch": r"\b(OSUM_KERNEL_OPT|OHNE_\w+|KEY_PROFILE|MODULE_KEYS)=|build-kernel\.sh[^\n]*--ohne",
}
HARDWARE = {
    "several-cpus": r"-smp\s",
    "devices": r"-M q35|-machine|intel-hda|usb-storage|nvme|-device ahci|qemu-xhci|bochs|virtio-gpu|vmware|-vga",
    "network": r"-netdev|-nic ",
    "desktop-driven": r"drive\.py",
}
USES_VM = r"qemu-system|\$QEMU|drive\.py|qemu\.sh"


def code_of(path):
    with open(path, errors="replace") as f:
        return "\n".join(line for line in f if not line.lstrip().startswith("#"))


def boot_words(code):
    """Boot words in front of script=, order-independent and without shell variables."""
    found = set()
    for raw in re.findall(r'-append\s+("[^"]*"|\S+)', code):
        head = re.sub(r"\$\{?\w+\}?", "", raw.strip('"').split("script=")[0])
        found.add(" ".join(sorted(head.split())))
    return sorted(found)


def classify(path):
    code = code_of(path)
    if not re.search(USES_VM, code):
        return None
    traits = [name for name, pattern in {**ALONE, **HARDWARE}.items() if re.search(pattern, code, re.I)]
    scripted = bool(re.search(r"script=sh ", code))
    return {"traits": traits, "words": boot_words(code), "scripted": scripted, "kernel_arg": "-kernel" in code}


def main():
    gates = {}
    for path in sorted(glob.glob("tools/*/run.sh")):
        entry = classify(path)
        if entry:
            gates[path.split("/")[1]] = entry
    shared = {g: e for g, e in gates.items() if e["kernel_arg"] and not set(e["traits"]) & set(ALONE)}
    print(f"VM gates: {len(gates)}")
    for name in ALONE:
        print(f"  needs its own guest, {name}: {sum(name in e['traits'] for e in gates.values())}")
    print(f"could share a kernel: {len(shared)}")
    for name in HARDWARE:
        print(f"  of these with {name}: {sum(name in e['traits'] for e in shared.values())}")
    by_words = collections.defaultdict(set)
    for gate, entry in shared.items():
        for words in entry["words"]:
            by_words[words].add(gate)
    print(f"distinct boot-word sets: {len(by_words)}")
    for words, members in sorted(by_words.items(), key=lambda kv: -len(kv[1]))[:10]:
        print(f"  {len(members):3} {words!r}: {' '.join(sorted(members)[:14])}")
    plain = sorted(g for g, e in shared.items() if e["scripted"] and not set(e["traits"]) & {"desktop-driven", "devices"})
    print(f"headless script gates without special devices: {len(plain)}: {' '.join(plain)}")
    if len(sys.argv) > 1:
        with open(sys.argv[1], "w") as f:
            json.dump(gates, f)


if __name__ == "__main__":
    main()
