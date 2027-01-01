# dirremove

`rm -rf` removes entries while it reads the directory. The kernel must hand out every entry that is left, so a directory
position is a place, never a count of live entries (`kernel/fs/vfsops.fi`, `kernel/sys/sysdents.fi`).

- `run.sh [kernel.mb]` -- gate `dirremove`: one reading pass empties a directory on OFS, FAT32, exFAT, ext4 and `/dev/shm`.
  Counter-proof: run it with a kernel from before 31.12.2026.
- `rmscan.h`, `rmscan.c` -- the remover; `tools/unterbau/t_dirtree.c` uses the same header.
