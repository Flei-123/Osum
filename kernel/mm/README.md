# kernel/mm

Physical frames, the kernel heap, shared and swapped pages, TLB shootdown.

Growable kernel memory (two building blocks, use these instead of a fixed array)
- `kwindow.fi`: a demand-committed window in every address space for system-wide tables (`grow_table`). Layout:
  `lib/kstate/kswin.fi`. Memory once committed stays committed, so a table keeps its peak size.
- `devwindow.fi`: not a table but device memory of store drivers (`k_ioremap`), 2 MiB entries in the same shared slot. Gates:
  `drvhw`, `gcbridge` (a 256 MiB BAR like the graphics aperture of an Intel GPU).
- `framewindow.fi`: scattered frames of a store driver as one range (`k_vmap`), 4 KiB entries in the same shared slot. Gate: `drvhw`.
- `pagevec.fi`: a record array of single frames for one kernel object (epoll, inotify); freed with the object.

Gates: `tools/kernel/memmap.py` (state region), `tools/unterbau` (`t_linuxsurface`, the `l_*` limit lines).
