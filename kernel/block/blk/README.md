# kernel/block/blk

Block layer bodies (RAM disk, ATA/AHCI/NVMe devices, sector cache, write-back, read/write paths).
`kernel/block/blk.fi` keeps the export block, the file header comment and one-line wrappers; the code lives here.

- `blkshare`: shared constants and statics (cache sizes, stream window `S_SECTORS_SEQ`).
- `blkata`: ATA port I/O, AHCI readiness, error/recover helpers.
- `blkdma`: ATA DMA setup/run, device flush bits, capacity.
- `blkstream`: sequential stream detection and window growth, cache device selection.
- `blkwbio`: write-back queue bounds, chunking and submission.
- `blkcache`: cache allocation, expansion, hit/miss counters.
- `blkflush`: lazy settle/touch, write-back flush and ordering.
- `blkserve`: serving reads from cache, device reads (ahci/ata/nvme), flush.
- `blkbarrier`: which fixed drives hold writes their own cache has not flushed yet.
- `blklost`: counter of acknowledged writes that never reached the device.
- `blkread` / `blkwrite`: public read/write paths (plain, crypt, mounted, raw, runs). Gates for paging reads: `tools/faultread`.

Callers: file systems and drivers through the wrappers in `blk.fi`. Gates: `fsck`, `fsrobust`, `ahci`, `nvmeinit`, `diskfault`.
