#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Groups the undefined symbols of a treeprobe JSON by kernel subsystem, optionally per bring-up stage.

usage: undefgroups.py <ladder.json> [--stages <x-stages.tsv> [--ratchet <file.ratchet>]] [--samples N]

Without --stages it prints one line per subsystem for the whole ladder. With a stage file (lines
"<stage><TAB><unit pattern>", matched per path segment from the right; see renoir-stages.tsv) every stage
counts the symbols that its units and all earlier stages need: the work list to reach that stage.
--ratchet compares each stage total with "<x>_<stage>_undefined_max" of the ratchet file (gate lkpidrm).
"""
import argparse
import json
import re
import sys
from pathlib import PurePosixPath

# First match wins: specific DRM/dma-buf groups before the generic prefixes they share.
SUBSYSTEM_RULES = [
    ("shim macro/inline", r"^[A-Z0-9_]+$"),
    ("drm kms/display helpers", r"^_*drm_(dp|dsc|hdcp|scdc|edid|hdmi|mode|connector|crtc|plane|atomic|encoder|"
                                r"framebuffer|fb|kms|helper|vblank|display|panel|bridge|property|object|color|"
                                r"client|fbdev|writeback|self_refresh|damage|rect|simple|probe|eld|format|"
                                r"get_format|gem_fb|aperture)"),
    ("drm kms/display helpers", r"^(hdmi_|.*_debugfs_init$)"),
    ("drm gem/prime", r"^_*drm_(gem|prime)"),
    ("drm scheduler", r"^_*drm_sched"),
    ("drm memory managers", r"^_*(drm_(buddy|mm|suballoc|gpuvm)|gpu_buddy)"),
    ("drm sync (syncobj/exec)", r"^_*drm_(syncobj|exec)"),
    ("drm core other", r"^_*drm_"),
    ("ttm", r"^_*ttm_"),
    ("dma-buf/fence/resv", r"^_*(dma_fence|dma_resv|dma_buf|sync_file)"),
    ("dma mapping/scatterlist", r"^_*(dma_|sg_|sgl_|swiotlb)"),
    ("pci/vga", r"^_*(pci|pcie|vga_|PCI)"),
    ("acpi/platform", r"^_*(acpi|dmi_|efi|amd_pmc|wmi|power_supply|backlight|x86_|boot_cpu|arch_)"),
    ("i2c/hwmon", r"^_*(i2c_|hwmon|devm_hwmon)"),
    ("logging", r"^_*(dev_(err|warn|info|dbg|notice|printk)|printk|pr_|dump_stack|warn_|__warn|_dev_|"
                r"__dynamic|drm_dbg)"),
    ("device model/sysfs/debugfs", r"^_*(sysfs_|debugfs_|kobject|kset|device_|dev_|devm_|devres|class_|"
                                   r"component_|seq_|get_device|put_device|platform_|register_|unregister_)"),
    ("user copy/files/ioctl", r"^_*(copy_from_user|copy_to_user|(lkpi_)?access_ok|put_user|fd|fget|fput|"
                              r"get_file|get_unused_fd|put_unused_fd|anon_inode|compat_ptr_ioctl|in_compat_syscall|"
                              r"default_llseek|simple_open|simple_read_from_buffer|single_open|single_release|"
                              r"kernel_write|vmemdup|untagged_addr|capable)"),
    ("runtime pm", r"^_*pm_runtime"),
    ("arch/fpu/per-cpu/numa", r"^_*(kernel_fpu|this_cpu|topology|node_|num_online_nodes|num_possible_nodes|pa$|"
                              r"virt_to_page|pgprot|ioremap|local64|get_order)"),
    ("firmware loading", r"^_*(request_firmware|release_firmware|firmware_)"),
    ("mm/hmm/kfd", r"^_*(mmu_|hmm_|migrate_|vma|vm_|mmap|get_user|pin_user|unpin_user|follow_|page|pfn|"
                   r"PFN|get_free|alloc_page|free_page|zone|memremap|mm_|kfd_|amdkfd|set_memory|si_meminfo|"
                   r"totalram|kmap|kunmap|vmap|vunmap|remap_|io_remap|shmem|folio|mmdrop|mmget|mmgrab|mmput|"
                   r"pid|get_pid|put_pid|put_task|ptrace|send_sig|fatal_signal|unmap_mapping|unlock_page|"
                   r"is_cow|is_zone_device)"),
    ("memory allocation", r"^_*(k[mvzc]?alloc|kfree|kvfree|vmalloc|vfree|vzalloc|kmem_|kmemdup|kstrdup|"
                          r"krealloc|kvmalloc|kcalloc|kvcalloc|kvzalloc|kmalloc)"),
    ("locking/atomics", r"^_*(mutex|spin|raw_spin|rwsem|down|up_|up$|rw_|atomic|ww_|lockdep|init_rwsem|"
                        r"percpu|refcount|kref|local_|preempt|rcu|synchronize_rcu|call_rcu|lock|seqcount)"),
    ("work/timers/scheduling", r"^_*(schedule|kthread|wake|queue_|flush_|cancel_|init_work|destroy_work|"
                               r"alloc_workqueue|delayed_work|msleep|usleep|udelay|mdelay|ndelay|ktime|"
                               r"hrtimer|timer|mod_timer|add_timer|del_timer|jiffies|wait|init_wait|"
                               r"prepare_to_wait|finish_wait|complete|init_completion|system_|irq_work|"
                               r"tasklet|round_jiffies|cpu|smp_|on_each_cpu|nr_cpu|current|signal|"
                               r"get_task|task_|interval)"),
    ("irq", r"^_*(request_irq|free_irq|irq_|enable_irq|disable_irq|synchronize_irq|request_threaded_irq|"
            r"generic_handle)"),
    ("data structures/strings", r"^_*(idr_|ida_|xa_|radix_|rb_|list_|bitmap|find_|hash|llist|sort|"
                                r"bsearch|kfifo|crc|guid|uuid|mem|str|sn?printf|vsn?printf|scnprintf|"
                                r"kasprintf|kstrto|simple_strto|seq_buf|div|int_sqrt|gcd|hex_|bin2hex)"),
]
COMPILED_RULES = [(name, re.compile(pattern)) for name, pattern in SUBSYSTEM_RULES]
OTHER = "other"


def subsystem_of(symbol):
    for name, rule in COMPILED_RULES:
        if rule.match(symbol):
            return name
    return OTHER


def load_stages(path):
    stages = []
    with open(path) as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or line.startswith("#"):
                continue
            stage, glob = line.split("\t", 1)
            if not stages or stages[-1][0] != stage:
                stages.append((stage, []))
            stages[-1][1].append(glob)
    return stages


def stage_units(all_units, stage, globs):
    # Every pattern must hit: a unit renamed by a tree bump would otherwise drop out and the stage would look better.
    units = set()
    for glob in globs:
        hits = {u for u in all_units if PurePosixPath(u).match(glob)}
        if not hits:
            sys.exit("undefgroups: pattern %s of stage %s matches no unit (stale after a tree bump?)" % (glob, stage))
        units |= hits
    return units


def needed_by(undefined_by, units):
    return {sym for sym, users in undefined_by.items() if any(u in units for u in users)}


def read_ratchet(path):
    limits = {}
    with open(path) as f:
        for line in f:
            key, _, value = line.strip().partition("=")
            if value:
                limits[key] = int(value)
    return limits


def check_ratchet(prefix, totals, limits):
    failed = False
    for stage, count in totals:
        key = "%s_%s_undefined_max" % (prefix, stage)
        if key not in limits:
            print("FAIL %s: no %s in the ratchet file" % (stage, key))
            failed = True
            continue
        within = count <= limits[key]
        failed = failed or not within
        print("%s %s %d%s%d" % ("OK" if within else "FAIL", stage, count, "<=" if within else ">", limits[key]))
    return not failed


def print_groups(title, symbols, samples):
    groups = {}
    for sym in symbols:
        groups.setdefault(subsystem_of(sym), []).append(sym)
    print("%s: %d undefined" % (title, len(symbols)))
    for name, syms in sorted(groups.items(), key=lambda item: (-len(item[1]), item[0])):
        print("  %4d  %-28s %s" % (len(syms), name, " ".join(sorted(syms)[:samples])))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("ladder_json")
    parser.add_argument("--stages")
    parser.add_argument("--ratchet")
    parser.add_argument("--samples", type=int, default=6)
    args = parser.parse_args()
    with open(args.ladder_json) as f:
        ladder = json.load(f)
    undefined_by = ladder.get("undefined_by")
    if not isinstance(undefined_by, dict):
        sys.exit("undefgroups: %s has no undefined_by map (not a treeprobe JSON?)" % args.ladder_json)
    if not args.stages:
        print_groups("all units", set(undefined_by), args.samples)
        return
    all_units = list(ladder.get("per_unit", {}))
    reached = set()
    totals = []
    for stage, globs in load_stages(args.stages):
        reached |= stage_units(all_units, stage, globs)
        needed = needed_by(undefined_by, reached)
        totals.append((stage, len(needed)))
        if not args.ratchet:
            print_groups("stage %s (%d units cumulative)" % (stage, len(reached)), needed, args.samples)
    if args.ratchet:
        prefix = PurePosixPath(args.stages).name.split("-")[0]
        sys.exit(0 if check_ratchet(prefix, totals, read_ratchet(args.ratchet)) else 1)


if __name__ == "__main__":
    main()
