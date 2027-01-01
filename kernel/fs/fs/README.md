# kernel/fs/fs — OFS core modules

Purpose: the OFS (Osum File System) implementation, split out of `kernel/fs/fs.fi`
by responsibility. Pure move, no behaviour change. Layer order = import order
(each module imports only the ones above it).

| Module | Responsibility |
|---|---|
| `fscbase` | superblock constants, scratch-buffer statics |
| `fscgeom` | geometry (bitmap/inode table/data start), block buffers, FS lock enter/leave |
| `fscattr` | inode attributes, times, permissions, inode get/set |
| `fscalloc` | inode release, bitmap access, block claim/search, free batches |
| `fscfree` | free-block count, leaf/dir page flush |
| `fscrelease` | giving a file's blocks back, tail first, committing on the way |
| `fscentry` | inode alloc, file shrink, directory-entry decoding, orphan reclaim |
| `fscextent` | where data ends and holes begin (`SEEK_DATA`, `SEEK_HOLE`) |
| `fscorphan` | unlinked files that are still held; sweep after a power cut (gate `tools/orphan`) |
| `fscmap` | block allocation and file block -> disk block mapping (direct/indirect/triple) |
| `fscread` | read paths, size changes, overwrite |
| `fscwritescan` | write paths, directory scan/index/lookup, entry iteration |
| `fscdirop` | directory add/remove/rename-in-place, child lookup |
| `fscresolve` | path walk with symbolic links (also inside a chroot), link-free real path |
| `fscpath` | path resolution, create/unlink/symlink/readlink, replace checks |
| `fscops` | rename, link, format, journal start |
| `fscmount` | mount and scan |

Entry point: `kernel/fs/fs.fi` keeps the export block and one-line wrappers, so
callers (`import fs.fs`) are unchanged.

Gates: `tools/entbuf/run.sh`, `tools/multicore/run.sh` (both read the module
through `tools/structure/catprog.sh`), fs gates in `tools/qa/gates.tsv`
(`areas=fs`), `tools/bigfree` (release larger than one journal transaction). Split plan and symbol map: `tools/structure/plans/fs_*`.
