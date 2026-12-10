# tools/fat

QEMU gates for the FAT32 driver (`kernel/fs/fat.fi`, `kernel/fs/fatio.fi`).

- `run.sh` / `cptempo.sh` -- gate `fat`: in-FAT copy speed with the 4-slot chain cache (r208).
- `chainfree.sh` -- gate `fatchainfree`: `rm` of a 40 MiB file does not hang, fsck.fat clean (r2298).
- `bigread.sh` -- gate `fatbigread` (r1403): a stick with the universal image's ESP geometry
  (FAT32, 146 MiB, spc 4) over xHCI; 12.4 MB + 80 MiB files read sha-equal over several rounds,
  read errors injected by QEMU blkdebug must surface as errors (never a wrong sha) and must not be
  cached by pcache/dcache; `cp` through the wlock reads back equal. Counter-proof: pass the old
  kernel, `bash tools/fat/bigread.sh <old.mb>` -> the flaky case is red.
- `fatmap.py` -- host helper: disk sector of a file's data cluster or of its FAT entry.

Run through `heavy`; ~6 min with KVM.
