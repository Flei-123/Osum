# kernel/sys

System call implementations; `sys/` holds the dispatch tables that call into these modules.

## Directory rights

`dirperm.fi` is the only place that decides who may add, remove or rename a directory entry (write and search
permission on the parent, sticky bit on OFS). Callers: `sysfile.fi` (unlink, rmdir, mkdir, symlink, link, rename),
`sysfd/sysfdopen.fi` (`O_CREAT`), `sysfifo.fi` (mknod), `usockpath.fi` (socket bind). A new system call that changes a
directory must call it.

Gate: `tools/unterbau/t_dirperm.c` (in `tools/unterbau/run.sh`).

- `sysmembarrier.fi`: membarrier(2); the barrier is the TLB shootdown interrupt. Gate: `tools/unterbau/t_membarrier.c`.
- `filemap.fi`: mmap/msync/mremap/exit side of shared file mappings (`docs/MMAP-SHARED.md`).
