# lib/ntfsshrink

Purpose: makes an existing NTFS volume smaller in place, so XoffiOS can be installed next to Windows. Works on sectors
only (`rd`/`wr` callbacks), no NTFS driver and no kernel state.

Entry points: `shrink.info` (sizes to offer), `shrink.check` (refuses a volume that must not be touched),
`shrink.run`, `shrink.recover` (after a power cut). Callers: `kernel/user/shrinkflow.fi` (installer wizard and
`dualcli`), `tools/ntfsshrink/shrinkhost.fi` (host test program).

| File | Job |
| --- | --- |
| `checks`, `hiber` | dirty flag, `$LogFile`, bad clusters, hibernated or fast-started Windows |
| `reloc` | moves everything beyond the new end below it |
| `balloc` | free clusters in `$Bitmap` |
| `mpatch`, `msplit` | new run list for a run moved in one piece / in several pieces (the attribute may grow) |
| `rjournal` | one-sector journal of the move in progress |
| `intent`, `steps`, `ptab` | the final cut: boot sectors, `$Bitmap`, `$BadClus`, GPT/MBR entry |

Rules:
- Every write is on the medium before the next one starts (`dev_wr` flushes). Recovery relies on that order.
- A piece is copied first, then `ST_COPIED` is journalled, then the record is patched. A patch is absolute bytes, so
  applying it twice is harmless.
- NTFS's own files (records 0-23) move in one piece or not at all; `$MFT` and `$Bitmap` never move.

Tests: `tools/ntfsshrink/run.sh` (images, model tests, a power cut at every write, mutations),
`tools/shrinkinst/run.sh` (the installer in QEMU).
