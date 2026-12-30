#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Assembler that works on the stack frame sits in a function that is never embedded, CPUID in one module.

    frameasm.py --root TREE

The compiler hands out no registers in a function with such a template (firn, regalloc/inline_asm.rs,
`asm_needs_base_path`): every value takes a slot in the frame. Embedded into a large function the template takes that one
along. The rule below is the compiler's; README.md has the numbers.
"""
import argparse
import re
import sys
from pathlib import Path

CPUID_HOME = "lib/libc/cpuid.fi"
KERNEL_CODE = ("kernel", "lib")
# Programs have stacks of their own in user space, the arm64 port has another allocator.
NOT_ON_A_KERNEL_STACK = ("kernel/user/", "kernel/arch/aarch64/")

LEAVES_OR_FRAMES = {"call", "ret", "iretq", "iret", "sysretq", "sysret", "sysexit", "swapgs", "leave", "enter", "int", "vmrun"}
PREFIXES = {"lock", "rep", "repe", "repne", "repz"}
FRAME_REGISTER = re.compile(r"(?:[re]?(sp|bp|bx)|(spl|bpl|bl|bh)|r(1[2-5])[dwb]?)")
LOCAL_TARGET = re.compile(r"\d+[bf]")
LABEL = re.compile(r"[\w.]+:\s*")
TEMPLATE = re.compile(r'asm\(\s*"((?:[^"\\]|\\.)*)"')
FUNCTION = re.compile(r"(?:export\s+)?fn\s+(\w+)")


def statements(template):
    for part in re.split(r"\\n|;", template):
        text = part.split("#")[0].strip()
        while label := LABEL.match(text):
            text = text[label.end():]
        words = text.split(None, 1)
        while len(words) == 2 and words[0] in PREFIXES:
            words = words[1].split(None, 1)
        if words:
            yield words[0], words[1].strip() if len(words) == 2 else ""


def reads_stack_pointer(mnemonic, operands):
    target, _, source = operands.partition(",")
    return mnemonic == "mov" and source.strip() == "rsp" and target.strip() != "rsp"


def works_on_frame(template):
    for mnemonic, operands in statements(template):
        if mnemonic in LEAVES_OR_FRAMES:
            return True
        if mnemonic.startswith("j") and not LOCAL_TARGET.fullmatch(operands):
            return True
        if reads_stack_pointer(mnemonic, operands):
            continue
        if any(FRAME_REGISTER.fullmatch(word) for word in re.findall(r"\w+", operands)):
            return True
    return False


def templates(source):
    """(line number, function, may it be embedded, template) of every asm block."""
    function, embeddable, attributes = "?", True, []
    for number, line in enumerate(source.splitlines(), 1):
        head = FUNCTION.match(line)
        if head:
            function, embeddable, attributes = head.group(1), "#[no_inline]" not in attributes, []
        elif line.startswith("#["):
            attributes.append(line.strip())
        elif line.strip() and not line.startswith("//"):
            attributes = []
        for template in TEMPLATE.findall(line):
            yield number, function, embeddable, template


def findings(root):
    for path in sorted(p for top in KERNEL_CODE for p in (root / top).rglob("*.fi")):
        name = path.relative_to(root).as_posix()
        for number, function, embeddable, template in templates(path.read_text(encoding="utf-8", errors="replace")):
            if name != CPUID_HOME and any(mnemonic == "cpuid" for mnemonic, _ in statements(template)):
                yield f"{name}:{number}: {function} runs CPUID itself, use libc.cpuid"
            elif embeddable and not name.startswith(NOT_ON_A_KERNEL_STACK) and works_on_frame(template):
                yield f"{name}:{number}: {function} works on the frame and lacks #[no_inline]"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=Path("."))
    found = list(findings(parser.parse_args().root))
    print("\n".join(found) or "frame assembler: every template has a function of its own")
    return bool(found)


if __name__ == "__main__":
    sys.exit(main())
