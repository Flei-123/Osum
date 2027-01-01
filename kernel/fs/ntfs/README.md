# kernel/fs/ntfs

Read-only NTFS (3.x). The facade `../ntfs.fi` is what the VFS imports; `--no-ntfs` builds swap it for `../ntfs-off.fi`.

- `ntfsvol.fi`: per-mount geometry, shared scratch memory, volume state (hibernated, dirty).
- `ntfsboot.fi`: mount probe (boot sector, $MFT, $UpCase).
- `ntfsrec.fi`: MFT records (fixups, cache) and attribute lookup including $ATTRIBUTE_LIST.
- `ntfsrun.fi`: run lists. `ntfsdata.fi`: attribute bytes (resident, sparse, compressed). `ntfslz.fi`: LZNT1.
- `ntfsdir.fi`: $I30 B-tree (listing, lookup). `ntfsname.fi`: UTF-16/UTF-8 and upcasing.
- `ntfsops.fi`: VFS operations. A node is the MFT record number, so there is no node table and no node limit.

Reads go through `../volio.fi` (BitLocker). Every number from the disk is range checked: Firn panics on overflow and
out-of-range access, and a damaged volume must never stop the kernel.

Gate: `tools/windrive` (real images, checksum proof, fuzz).
