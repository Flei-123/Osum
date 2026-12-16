# tools/fat

QEMU gates for the FAT32 driver (`kernel/fs/fat.fi`, `kernel/fs/fatio.fi`, `kernel/fs/fatrun.fi`).

- `run.sh` / `cptempo.sh` -- gate `fat`: in-FAT copy speed with the 4-slot chain cache (r208).
- `chainfree.sh` -- gate `fatchainfree`: `rm` of a 40 MiB file does not hang, fsck.fat clean (r2298).
- `bigread.sh` -- gate `fatbigread` (r1403): a stick with the universal image's ESP geometry
  (FAT32, 146 MiB, spc 4) over xHCI; 12.4 MB + 80 MiB files read sha-equal over several rounds,
  read errors injected by QEMU blkdebug must surface as errors (never a wrong sha) and must not be
  cached by pcache/dcache; `cp` through the wlock reads back equal. Counter-proof: pass the old
  kernel, `bash tools/fat/bigread.sh <old.mb>` -> the flaky case is red.
- `runwrite.sh` -- gate `fatrun` (r1469): 4 KiB `write()` calls (`/bin/cp`) onto FAT32 volumes with 512 B and
  2 KiB clusters over IDE (`kernel/fs/fatrun.fi` batches the data sectors of one write into one block write; clusters
  that are overwritten in full are not zeroed first). Bytes read back with mtools, `fsck.fat` clean, block writes per 100
  sectors from `/proc/diskstats` <= 60. Counter-proof: `FATRUN_OLD_REF` (default 3e53c680b, the main before the change) writes
  one block per sector (100 per 100). Why: one 4 KiB write held the fs lock with irqs off for up to 2 s on the Surface NVMe.
  The copies use `/bin/cp` (4096 B per `write()`, like `cat`). Full-disk case: a copy onto a volume with 64 free clusters must
  fail (`cp` rc 1, short write from `write_data`), keep only the bytes that fit and leave `fsck.fat` clean; the old build
  reports success and leaves a file bigger than its data.
- `fatmap.py` -- host helper: disk sector of a file's data cluster or of its FAT entry.

Run through `heavy`; ~6 min with KVM.
