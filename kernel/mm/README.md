# kernel/mm

Physical frames, the kernel heap, shared and swapped pages, TLB shootdown.

Growable kernel memory (two building blocks, use these instead of a fixed array)
- `kwindow.fi`: a demand-committed window in every address space for system-wide tables (`grow_table`). Layout:
  `lib/kstate/kswin.fi`. Memory once committed stays committed, so a table keeps its peak size.
- `pagevec.fi`: a record array of single frames for one kernel object (epoll, inotify); freed with the object.

Gates: `tools/kernel/memmap.py` (state region), `tools/unterbau` (`t_linuxsurface`, the `l_*` limit lines).
