#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Verify that fpu.apply runs early (after IDT, before hw_scan) and no SSE/AVX
instructions are reachable in kernel code that executes before fpu.apply."""

import re
import struct
import subprocess
import sys

HDR_RE = re.compile(r"^[0-9a-f]+ <([^>]+)>:$")
TGT_RE = re.compile(r"\b(?:call|jmp|j[a-z]+)\s+[0-9a-f]+ <([^>+]+)(?:\+0x[0-9a-f]+)?>")
LEA_RSI_RE = re.compile(r"lea\s+rsi,\[rip\+0x[0-9a-f]+\]\s+#\s+([0-9a-f]+)")
CALL_ADD_RE = re.compile(r"call\s+[0-9a-f]+ <_F0\.initstage__add(?:_timed)?>")
SSE_RE = re.compile(
    r"\b(?:xmm|ymm|zmm)\d+\b|\b(?:movups|movaps|movdqu|movdqa|movss|movsd)\b"
)

STAGE_REGISTERS = (
    "_F0.stage_early__register",
    "_F0.stage_core__register",
    "_F0.stage_bus__register",
)


def load_elf_segments(elf_path):
    data = open(elf_path, "rb").read()
    e_phoff = struct.unpack_from("<Q", data, 32)[0]
    e_phentsize, e_phnum = struct.unpack_from("<HH", data, 54)
    segs = []
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        p_type, _, p_offset, p_vaddr, _, p_filesz, _, _ = struct.unpack_from(
            "<IIQQQQQQ", data, off
        )
        if p_type == 1:
            segs.append((p_vaddr, p_filesz, p_offset))
    return data, segs


def read_u64(data, segs, vaddr):
    for va, fsz, foff in segs:
        if va <= vaddr < va + fsz:
            return struct.unpack_from("<Q", data, foff + (vaddr - va))[0]
    return None


def load_text_symbols(elf_path):
    out = subprocess.run(
        ["nm", "-n", elf_path], capture_output=True, text=True, check=True
    ).stdout
    addr_to_sym = {}
    for line in out.splitlines():
        parts = line.split()
        if len(parts) == 3 and parts[1] in ("T", "t"):
            addr_to_sym[int(parts[0], 16)] = parts[2]
    return addr_to_sym


def disassemble(elf_path, data, segs, addr_to_sym):
    out = subprocess.run(
        ["objdump", "-d", "--no-show-raw-insn", "-M", "intel", elf_path],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    calls, sse, steps_by_reg = {}, {}, {r: [] for r in STAGE_REGISTERS}
    cur, last_rsi = None, None
    for line in out.splitlines():
        m = HDR_RE.match(line)
        if m:
            cur = m.group(1)
            calls[cur] = set()
            sse[cur] = []
            last_rsi = None
            continue
        if cur is None or "\t" not in line:
            continue
        ins = line.split("\t", 1)[1]
        t = TGT_RE.search(ins)
        if t and t.group(1) != cur:
            calls[cur].add(t.group(1))
        if SSE_RE.search(ins):
            sse[cur].append(ins.strip())
        if cur in steps_by_reg:
            lm = LEA_RSI_RE.search(ins)
            if lm:
                last_rsi = int(lm.group(1), 16)
            if CALL_ADD_RE.search(ins) and last_rsi is not None:
                target = read_u64(data, segs, last_rsi)
                steps_by_reg[cur].append(addr_to_sym.get(target, hex(target or 0)))
                last_rsi = None
    return calls, sse, steps_by_reg


def reachable(roots, calls):
    parent = {r: None for r in roots if r in calls}
    queue = list(parent.keys())
    idx = 0
    while idx < len(queue):
        fn = queue[idx]
        idx += 1
        for nxt in calls.get(fn, ()):
            if nxt in calls and nxt not in parent:
                parent[nxt] = fn
                queue.append(nxt)
    return parent


def find_fpu_step_index(ordered_steps, calls):
    for i, step in enumerate(ordered_steps):
        if step == "_F0.fpu__apply":
            return i, step
        if "_F0.fpu__apply" in reachable([step], calls):
            return i, step
    return None, None


def format_path(fn, parent):
    chain = []
    cur = fn
    while cur is not None:
        chain.append(cur)
        cur = parent[cur]
    return " -> ".join(reversed(chain))


def main():
    if len(sys.argv) != 2:
        print("usage: check_elf.py <kernel.elf>", file=sys.stderr)
        return 2
    elf_path = sys.argv[1]
    data, segs = load_elf_segments(elf_path)
    addr_to_sym = load_text_symbols(elf_path)
    calls, sse, steps_by_reg = disassemble(elf_path, data, segs, addr_to_sym)

    ordered = []
    for reg in STAGE_REGISTERS:
        ordered.extend(steps_by_reg[reg])
    if not ordered:
        print("FAIL: no init steps decoded from ELF")
        return 1

    fpu_idx, fpu_step = find_fpu_step_index(ordered, calls)
    idt_idx = (
        ordered.index("_F0.stage_core__descriptor_tables")
        if "_F0.stage_core__descriptor_tables" in ordered
        else None
    )
    hw_idx = (
        ordered.index("_F0.stage_bus__hw_scan")
        if "_F0.stage_bus__hw_scan" in ordered
        else None
    )

    errors = []
    if fpu_idx is None:
        errors.append("fpu.apply not reached in stage_early/stage_core/stage_bus")
    else:
        if idt_idx is None or fpu_idx <= idt_idx:
            errors.append(
                f"fpu.apply ({fpu_step} #{fpu_idx}) must run after descriptor_tables (#{idt_idx})"
            )
        if hw_idx is None or fpu_idx >= hw_idx:
            errors.append(
                f"fpu.apply ({fpu_step} #{fpu_idx}) must run before hw_scan (#{hw_idx})"
            )

    pre_roots = ordered[:fpu_idx] if fpu_idx is not None else ordered
    pre_roots = pre_roots + ["_F0.fpu__apply"]
    pre_map = reachable(pre_roots, calls)
    sse_hits = sorted(fn for fn in pre_map if sse.get(fn))

    print(
        f"steps={len(ordered)} idt=#{idt_idx} fpu=#{fpu_idx}({fpu_step}) "
        f"hw_scan=#{hw_idx} pre_reachable={len(pre_map)} pre_sse={len(sse_hits)}"
    )
    for fn in sse_hits[:12]:
        print(f"  SSE {fn} x{len(sse[fn])}: {sse[fn][0]}  [{format_path(fn, pre_map)}]")
    if sse_hits:
        errors.append(f"{len(sse_hits)} pre-fpu.apply functions contain SSE/AVX instructions")

    for err in errors:
        print(f"FAIL: {err}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
