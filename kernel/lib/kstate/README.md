# kernel/lib/kstate

Offsets of the kernel state region (the `state` base address handed to `kernel_main`), one file per topic.
Every constant is a byte offset (`*_OFF`), a size (`*_MAX`, `*_BYTES`) or a counter slot inside that region;
`kernel/lib/kstate.fi` keeps only the accessors (`get`, `set`, `add`, `get8`, `set8`, `mode_on`, `mode_add`, `mode_del`, `mode_word`).

| Module | Holds |
| --- | --- |
| `ksmem` | frame bitmap, heap, IDT/GDT/TSS, memory map, paging switches |
| `ksproc` | task table, scheduler counters, SMP/per-CPU blocks, FPU, signals, exec/ELF loader, POSIX process state |
| `ksfs` | block cache, disk and VFS state, file types, journal, pipes, file locks, path buffers |
| `ksio` | key ring, console, TTY, keyboard/hotkey state, mouse, serial |
| `ksnet` | network monitor, eBPF tables, sockets, module loader state |
| `kswin` | virtual layout of the kernel window: where each growable table lives (`mm/kwindow.fi`) |
| `ksgfx` | window manager, display and LUT pages, tiling, blur, codec, GPU pages |
| `kssec` | AES-NI, Argon2, SHA, random, capabilities, time, multi-user state |
| `ksplat` | suspend/wake, ACPI events and AML, audio pages, the mode vector (`MODE_OFF`, `MODE_WORDS`), service-pack counters |

Readers write `ksproc.MAX_TASKS` and `import lib.kstate.ksproc`; `kstate.X` only exists for the accessor functions.
Numeric boot words (`M_*`) are in `kernel/lib/modes/modeadhoc.fi` (ratchet list `tools/bootwords/adhoc.txt`).
A constant that depends on another module's constant imports that module (no cycles: the split script checks it).

A table whose size follows the load does not belong into the state region: give it a slot in `kswin` and grow it with
`kwindow.grow_table`. `init/bootreclaim.fi` lists the parts of the region that were freed this way.

New region: add the `*_OFF`/`*_MAX` pair to the matching module and keep the map in `tools/kernel/memmap.py` green (gate `memmap`).
Gates reading these files: `tools/kernel/memmap.py`, `kdatalayout`, `limits`, `entbuf`, `bootwords`, `bootwordreg`, `kstateaudit`,
and the per-round gates (`k13`..`k18`, `aesni`, `argon`, `krypto`, `codec`, `tiling`, ...) which grep the constants.
