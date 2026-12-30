# tools/kstack

A kernel stack has 128 KiB (`taskconst.KSTACK_FRAMES`), the painted page below it catches an overflow only after the fact,
and a timer interrupt runs on the stack of the task it interrupts. These checks keep the depth inside.

- `static.sh` (gate `kstackstatic`) needs no boot: `frameasm.py` on the sources, `depth.py` on a built kernel, and samples
  that must go red.
- `run.sh` (gate `kstack`) boots the audit desktop: no `KERNEL STACK OVERFLOW` line, and `depth.py` on that kernel.

## Never embedded

Functions marked `#[no_inline]` with a pointer to this file must stay calls. The compiler (Firn 0.1.6161) gives up on
registers in two cases, and then every value of the function takes its own 8 bytes of stack:

1. A template works on the frame: `call`, `iretq`, `push rbx`, anything with `rsp`, `rbp` or a callee-saved register.
   Embedded into a large function the template takes that one along: one CPUID query made the frame of `hv.stage` 100 KiB.
   So such a template has a small function of its own, and CPUID has one module, `libc.cpuid`.
2. Values times blocks exceed 8 million. Accessors that are called a thousand times in one function get it there:
   `usbwin.at` made 111 KiB out of `usbhot.silence_check`, which the timer interrupt runs, and the text writers of
   `iwl_w` made 144 KiB out of `/proc/wlan`.

`FIRN_RA_WARN=1 OSUM_BUILD_CACHE=off tools/build-kernel.sh ...` lists the functions of the first case with their size, and
`depth.py KERNEL.elf --path FUNCTION` prints the deepest chain below a function.

## What the numbers leave out

`depth.py` follows direct calls and one call through a pointer. A recursion counts every function of its cycle once, so an
unbounded one is not caught here.
