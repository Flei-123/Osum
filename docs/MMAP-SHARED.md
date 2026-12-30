# Shared file mappings

## Rule
A file has at most **one page object**; object page `n` is file page `n`. Every `MAP_SHARED` mapping of the file maps
those frames, whatever its offset, length or protection. While the object exists it holds the newest bytes.

There is no unified page cache: `read`/`write` still go through the block and page caches, and `fs/mapview` overlays
the object on them under the fs lock. One authority per byte is enough for coherence, so the read/write paths of
unmapped files stay as they were.

## Parts
| Module | Job |
|---|---|
| `sys/filemap` | mmap, msync/munmap write-back, mremap, exec/exit |
| `fs/mapview` | read/write/shrink/unlink see the object |
| `fs/mapfile` | pages between object and file (write-back writes only pages that differ) |
| `fs/mapfault` | fault on a page that is not there: read it in, or `SIGBUS` beyond the end of the file |
| `fs/mapcut` | shrink: take pages away from every mapping, free them |
| `sched/proc/procfmap` | the page table marker (`PAGE_LAZY \| PAGE_FMAP`) |

Mapping records (`fs/unixsock`: task, object, base, first file page, pages) are the reverse map. `munmap` of a part
trims or splits them.

## Lock order
vm lock of the task -> fs lock -> `demand_lock` (spin, only around a page table entry).
The fault handler takes only the fs lock (recursive), so a kernel copy into a mapped buffer may fault under it.

## Cases
- **Shrink**: entries of pages beyond the new end become markers, TLBs are flushed, then the frames are freed. The tail
  of the last page is zeroed.
- **Growth**: markers resolve on the next access.
- **fork**: entries, markers and records are copied; frames are shared.
- **unlink / inode release**: the object stops being a file view and keeps its pages as anonymous memory.
- **MAP_PRIVATE** while an object exists: copy-on-write view of it. Otherwise a private copy, as before.
- **Read or allocation error** on fill: `mmap` fails with `ENOMEM`; in a fault the process gets `SIGSEGV`.
  A page is published only after its content is in it (readers must never see the zero frame).
- **Write-back error**: `msync`/`fsync` report it as before.

## Limits (see the report for open points)
- `mmap` reads the whole mapped part of the file at once.
- No timer write-back; pages reach the disk at `msync`, `fsync`, `sync`, `munmap`, exec and exit.
- 512 objects and 1024 mapping records system wide.
- A page that appears by growth and is first touched after the last close of an unlinked file reads as zero.
- `mprotect` cannot add `PROT_WRITE` to a mapping made without it.

## Tests
`tools/mapcoherent` (QEMU, 4 CPUs, two boots, counter-proofs against older kernels).
