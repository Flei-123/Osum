# OFS-JOURNAL.md -- what survives a power failure, and what does not

The mode is `data=ordered`, as in ext4: metadata goes through a redo journal,
file contents go straight to their home blocks. Code: `kernel/fs/ofsj.fi` and
`kernel/fs/ofsj/`. Gate: `tools/fsrobust/run.sh`.

---

## 1. The decision: journal, not copy-on-write

### 1.1 In OFS the inode number *is* the position on disk

```
inode_block_of(ino) = itable + (ino - 1) / inodes_per_block
```

That is neither a table nor a mapping: the number is the address, and OFS hands
exactly this number to the VFS as the node. Copy-on-write puts a changed inode
somewhere else, which leaves two expensive choices:

* **An indirection table** (like the ZFS object set or the btrfs root tree). It
  is a second structure that has to be written atomically itself.
* **A new inode number per write.** That breaks `stat` (the number is the
  identity of a file), the name index, hard links and `rename`.

### 1.2 Copy-on-write needs more than one bit per block

While the old and the new root are both valid, a block belongs to both. The OFS
bitmap has one bit per block; it would have to become a counter, which changes
the format of every existing disk. The journal only uses **two superblock
words** that were zero before, and zero still means "as before".

### 1.3 What copy-on-write would do better

It writes every block once; the journal writes journaled blocks twice. Since
only metadata is journaled, this no longer applies to file contents. Snapshots
would be nearly free with copy-on-write; OFS builds them in ring 3 instead.

---

## 2. The procedure

A **redo journal with immediate checkpoint**. One transaction runs like this:

```
  0. DATA        file contents go to their home blocks (write-behind table)
  1. INTENT      every metadata block goes into the journal first; the slot
                 remembers where the block belongs and a hash of its content
  2. COMMIT      target table and head block, then the file data of step 0 is
                 flushed, then -- last, and in ONE sector -- the commit block
                 with sequence number and checksum, then FLUSH CACHE again
  3. CHECKPOINT  every slot goes to its target
  4. CLEAR       the commit block is zeroed
```

**The commit sector is the switch.** Before it the old state holds, after it the
new one. It is one sector because a sector is the smallest unit a disk makes any
promise about.

### What is journaled

Bitmaps, inodes, pointer blocks, directory entries and symlink targets. File
contents are not: `ofsj.write_data` writes them in place. The one exception: a
block that already has a slot in the open transaction is updated in that slot,
because its checkpoint would otherwise undo the write.

### Rules that keep ordered mode safe

* **Data before metadata.** `jdata.sync_data` makes every file block written in
  place durable before the next commit record. A newly allocated block therefore
  never shows old foreign data after a crash.
* **Freed blocks are not reused before the commit of their release.** On disk
  they still belong to the old owner. The allocator also reads the committed
  bitmap and skips what is taken there. A nearly full volume commits first
  instead of reporting a false ENOSPC.
* **No stale checkpoint.** A freshly allocated data block that the write is
  going to fill is not zeroed through the journal.
* **A failed data write aborts the journal**, because pending metadata may point
  at exactly those blocks.
* **fsync** returns only after data and metadata are on the medium.

### Layout on disk

The journal area lies **between the inode table and the data area**. The bitmap
already marks everything before `data_start` as used, so the allocator, `df` and
`fsck` need no special case.

```
  jstart + 0        head:     magic, sequence number, count
  jstart + 1..8     targets:  512 block numbers of eight bytes each
  jstart + 9..520   payload:  512 blocks
  jstart + 521      commit:   magic, sequence number, count, checksum
                              -------- 522 blocks
```

### Reading during a transaction

`fs.fi` reads and writes the same block several times in one transaction
(`block_alloc` reads the bitmap, sets a bit, writes it). `ofsj.read` therefore
returns the block **from the journal** while it is part of the open transaction,
or the same block would be handed out twice.

### Where it hooks in

At **`fs.enter` and `fs.leave`**, the pair around every critical section. They
are reentrant, so "create a file" is ONE transaction: the commit happens only
when the outermost caller leaves.

---

## 3. What happens after a power failure

| power lost ... | valid commit? | what `mount` does | metadata |
|---|:--:|---|---|
| during step 1 | no | nothing | the **old** state, consistent |
| while writing the commit sector | magic yes, sum no | discards | the **old** state |
| during step 3 | yes | replays everything | the **new** state |
| during step 4 | yes | replays once more | the **new** state |

Replaying is **repeatable**, so the last two cases are the same.

### What this means for file contents

| operation | after a crash before the commit |
|---|---|
| overwriting existing bytes | each sector is old or new; the file may be a mix |
| appending, filling holes | the old size; new blocks are not part of the file |
| write to a temp file + `rename` | the old file or the new one, never a mix |
| anything followed by a successful `fsync` | the new contents |

A program that needs "all old or all new" writes a temp file and renames it.

### The checksum is not decoration

A half-written commit sector could already carry the magic but not yet the
numbers. `tools/fsrobust/corrupt.py jmuell` builds a commit block with the right
magic, a plausible count and a WRONG sum; the kernel mounts the image and
replays nothing.

### Formatting

The superblock is written **last** by `fs.format_as`, so an interrupted format
leaves "no disk of this kind" instead of a valid magic over garbage.

---

## 4. Why file contents are not journaled

Journaling them (`data=journal`) wrote every byte twice and made large writes
slow. The only thing it bought on top of `data=ordered` was atomic in-place
overwrite, which Linux does not promise by default either. The owner decided on
2026-12-28 that a file overwritten in place may be half old and half new after a
crash. This covers **only** the contents of overwritten data: metadata stays
atomic, and the rules of section 2 still hold.

---

## 5. The proof: SIGKILL in the middle of writing

QEMU is killed with `-9` while the guest writes; the disk runs with
`cache=directsync`, otherwise the page cache of the host would survive the kill
and nothing would be measured. The same kernel then boots on the same bytes and
checks them with `fsrv` (ring 3) and `fsck`, and the host reads the image.

* `crash.sh` + `check.py`: files stay consistent. A file overwritten in place
  may be torn between sectors, never inside one, and may be newer than the last
  committed metadata, never older.
* `ordered.sh` + `ordered_check.py` with `kernel/user/fsrord.fi`: one file per
  promise (overwrite, fsync, temp + rename, freed and reused blocks, fresh
  blocks). Every sector must hold whole data of its own file. Even runs boot
  with `nowblazy` (every block written through at once), odd runs keep the data
  in the write-behind table.
* Counter-proof: with the word `nojournal` the same kills damage the disk.

Limit of the proof: a kill cannot show a reordering inside the disk cache, and
the window between a missing data flush and the commit record is too narrow to
be hit reliably. That rule is therefore checked at the block device:

* `order.sh` + `order_check.py`: every request is logged with QEMU's
  `blklogwrites`; no write outside the journal may be unflushed when a commit
  record is issued. On a filled volume it also bounds the transaction size, so
  the allocator cannot journal bitmap blocks it only scanned.

---

## 6. What it costs

For a transaction with `n` distinct metadata blocks and `d` data blocks:

| | block writes |
|---|---|
| without journal | `n + d` |
| with journal | `2n + d + ceil(n/64) + 3` |
| plus | the cache flushes of the commit |

The fixed overhead matters for small metadata changes and not for large writes.

---

## 7. What this does NOT protect against

This list is the most important section: everything above holds only under these
assumptions.

1. **A disk that lies.** A write cache that ignores FLUSH CACHE can put the
   commit record on the medium BEFORE the payload or the data.
2. **A torn sector outside the commit.** The checksum covers the commit sector
   and the journal payload. A data block the disk returns half written is not
   detected; that needs a checksum per block and another format.
3. **Bit rot.** `fsck` only finds what violates the structure.
4. **Atomic overwrite of file contents.** See sections 3 and 4.
5. **Two cores at once.** There is one transaction state (`kstate.JR_OFF`),
   guarded by `atomic.L_FS`; writers run one after the other.
6. **Raw writes to `/dev/hda`.** They bypass the journal, as in any Unix.
7. **A change larger than one transaction.** Above 512 journaled blocks it is
   split: each piece is atomic, the sequence is not. Writes and releases commit
   on the way (`ofsj.chunk`). A release (unlink, shrink, rename over a file)
   works from the tail and takes the name away first, so a crash in between
   leaves a shorter file or a nameless inode, never a block that is both free
   and mapped.
8. **`create` and `write` as TWO system calls.** A new, not yet written file
   survives a crash with zero bytes.
9. **FAT.** `kernel/fat.fi` has none of this.
10. **A power failure during formatting**, beyond leaving the disk unmountable.

---

## 8. How to switch it on

| | |
|---|---|
| image on the host | `mkfs.py build <image> <blocks> --v3 --journal ...` |
| format in the kernel | word `jrnlfmt` on the command line |
| switch off (counter-proof) | word `nojournal` |
| inspect | `/bin/fsck /dev/hda` reports `journal = <blocks>` and `joffen = 0/1` |

Without a journal area a zero in `SB_JSTART` means "no journal". An older kernel
reads a disk WITH a journal without knowing about it: it only sees a data area
that starts a little later.
