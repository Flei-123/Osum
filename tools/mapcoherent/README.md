# tools/mapcoherent

Gate for shared file mappings (`docs/MMAP-SHARED.md`). `bash run.sh` boots the guest twice (the first run is killed
without unmapping) and then proves that older kernels fail.

| Program | Checks |
|---|---|
| `t_mapcoherent` | write/read against a mapping in two processes, shrink, reused inode, fsync |
| `t_mapshape` | overlapping offsets, big and read-only mappings, mremap, SIGBUS, partial munmap, exec, exit |
| `t_mapfsx` | 200000 random operations of four processes against a model |
| `t_mapwal` | two SQLite writers in WAL mode, `integrity_check` |

All but the first also run on Linux as the reference. `SQLITE_ZIP` names the SQLite amalgamation.
