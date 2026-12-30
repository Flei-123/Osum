#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Stack budget of a built kernel, read from its disassembly.

    depth.py KERNEL.elf [--tree TREE] [--path FUNCTION]...

Every function without a direct caller starts a chain: the system call entry, the interrupt entries, the task bodies and the
targets of function pointers. The worst case of a task is the deepest chain into a call through a pointer, plus the deepest
chain behind one, plus an interrupt on top. A cycle of functions counts each of them once.
"""
import argparse
import collections
import re
import subprocess
import sys
from pathlib import Path

PAGE = 4096
# The largest frames with a reason are `s3.cycle` and `x25519`; the compiler's fallback made frames of 67 to 144 KiB.
FRAME_LIMIT = 24 * 1024

INTERRUPT_ENTRY = re.compile(r"isr\d+(_flat)?")
RESERVES = re.compile(r"\bsub\s+\$0x([0-9a-f]+),%rsp")
CALLS = re.compile(r"\b(?:call|jmp)\s+[0-9a-f]+ <([^>+]+)>")
CALLS_POINTER = re.compile(r"\bcall\s+\*")

Chain = collections.namedtuple("Chain", "depth function")


class CallGraph:
    def __init__(self, elf):
        self.frame = {}
        self.calls = collections.defaultdict(set)
        self.call_pointers = set()
        self._read(elf)
        self.groups = self._cycles()
        self.group_of = {name: i for i, group in enumerate(self.groups) for name in group}
        callees = self._callees()
        self.callers = self._callers(callees)
        self.below = self._deepest(callees)
        self.into = self._deepest(self.callers, reverse=True)

    def _read(self, elf):
        dump = subprocess.Popen(["objdump", "-d", "--no-show-raw-insn", elf], stdout=subprocess.PIPE, text=True)
        current = None
        for line in dump.stdout:
            if line.endswith(">:\n"):
                current = line[line.index("<") + 1:-3]
                self.frame.setdefault(current, 8)
            elif "push" in line:
                self.frame[current] += 8
            elif "%rsp" in line and (reserve := RESERVES.search(line)):
                self.frame[current] += int(reserve.group(1), 16)
            elif "call" in line or "jmp" in line:
                self._note_call(current, line)
        if dump.wait() or not self.frame:
            sys.exit(f"{elf}: objdump shows no functions")

    def _note_call(self, caller, line):
        target = CALLS.search(line)
        if target:
            self.calls[caller].add(target.group(1))
        elif CALLS_POINTER.search(line):
            self.call_pointers.add(caller)

    def _cycles(self):
        """Functions that reach each other, as groups, callees before callers (Tarjan)."""
        order, low, stack, waiting, groups = {}, {}, [], set(), []

        def visit(name):
            order[name] = low[name] = len(order)
            stack.append(name)
            waiting.add(name)
            for callee in self.calls[name] & self.frame.keys():
                if callee not in order:
                    visit(callee)
                    low[name] = min(low[name], low[callee])
                elif callee in waiting:
                    low[name] = min(low[name], order[callee])
            if low[name] == order[name]:
                group = stack[stack.index(name):]
                del stack[-len(group):]
                waiting.difference_update(group)
                groups.append(group)

        for name in list(self.frame):
            if name not in order:
                visit(name)
        return groups

    def _callees(self):
        return [{self.group_of[callee] for name in group for callee in self.calls[name] if callee in self.frame} - {i}
                for i, group in enumerate(self.groups)]

    def _callers(self, callees):
        callers = [set() for _ in self.groups]
        for i, called in enumerate(callees):
            for callee in called:
                callers[callee].add(i)
        return callers

    def _deepest(self, neighbours, reverse=False):
        """(depth, next group) of the deepest chain through the neighbours, own frames included."""
        best = [(0, None)] * len(self.groups)
        for i in sorted(range(len(self.groups)), reverse=reverse):
            depth, following = max(((best[n][0], n) for n in neighbours[i]), default=(0, None))
            best[i] = (depth + sum(self.frame[name] for name in self.groups[i]), following)
        return best

    def deepest_below(self, names):
        return max(Chain(self.below[self.group_of[name]][0], name) for name in names)

    def deepest_into(self, names):
        return max(Chain(self.into[self.group_of[name]][0], name) for name in names)

    def entries(self):
        """Functions without a caller outside their own cycle."""
        return [name for group, callers in zip(self.groups, self.callers) if not callers for name in group]

    def chain(self, name):
        group = self.group_of[name]
        while group is not None:
            yield self.groups[group]
            group = self.below[group][1]


def constant(path, name):
    found = re.search(rf"^const {name}: u64 = (\d+)", path.read_text(encoding="utf-8"), re.M)
    return int(found.group(1)) if found else sys.exit(f"{path}: no constant {name}")


def budget(graph, tree):
    """(what, octets, where, limit) for every row of the report."""
    task_stack = constant(tree / "kernel/sched/taskconst.fi", "KSTACK_FRAMES") * PAGE
    # The smallest of the stacks an interrupt entry starts on.
    interrupt_stack = constant(tree / "kernel/arch/x86_64/idt.fi", "NMI_STACK_BYTES")
    entries = graph.entries()
    interrupts = [name for name in entries if INTERRUPT_ENTRY.fullmatch(name)]
    frame = max(Chain(size, name) for name, size in graph.frame.items())
    interrupt = graph.deepest_below(interrupts)
    behind = graph.deepest_below(set(entries) - set(interrupts))
    into = graph.deepest_into(graph.call_pointers) if graph.call_pointers else Chain(0, "-")
    worst = Chain(into.depth + behind.depth + interrupt.depth, f"{into.function} -> {behind.function} + {interrupt.function}")
    return [("largest frame", *frame, FRAME_LIMIT), ("interrupt", *interrupt, interrupt_stack), ("task", *worst, task_stack)]


def print_chain(graph, name):
    used = 0
    for group in graph.chain(name):
        for function in group:
            used += graph.frame[function]
            print(f"  {used:7} {graph.frame[function]:6} {function}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("elf")
    parser.add_argument("--tree", type=Path, default=Path("."))
    parser.add_argument("--path", action="append", default=[], metavar="FUNCTION")
    options = parser.parse_args()
    sys.setrecursionlimit(100_000)
    graph = CallGraph(options.elf)
    for name in options.path:
        print_chain(graph, name)
    over = 0
    for what, octets, where, limit in budget(graph, options.tree):
        over += octets > limit
        print(f"{'over' if octets > limit else 'fits'}  {what}: {octets} of {limit} octets, {where}")
    return bool(over)


if __name__ == "__main__":
    sys.exit(main())
