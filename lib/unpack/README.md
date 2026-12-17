# lib/unpack

Guest-side readers for foreign app packages (stage 2 of `docs/FOREIGN-APPS.md`), written in Firn on top of
the toolchain's `compress.*` (xz/LZMA2, zstd, gzip/zlib, bzip2) and `std.tar` / `std.safefs`.

| file | job |
|---|---|
| `ar.fi` | `ar` container of a .deb (members as views, no copy) |
| `deb.fi` | control fields + safe extraction of the data tar (any compression std.tar detects) |
| `sqmeta.fi` | squashfs 4 superblock, block inflate (gzip/xz/zstd), metadata tables |
| `sqimage.fi` | loaded tables, inode accessors, file data (blocks + fragment tail) |
| `sqwalk.fi` | directory tree -> flat entry list |
| `sqextract.fi` | safe extraction (names/links judged before the first byte is written) |
| `squashfs.fi` | public API: `sq_open`, `sq_find`, `sq_read_file`, `sq_extract_all` |

Callers: none on the device yet (the install dialog `foreigninst` is open, roadmap r1823). Test and demo program:
`tools/unpack/probe.fi`; gate `bash tools/unpack/run.sh` (oracles: dpkg-deb, unsquashfs, mksquashfs; mutants).
Limits are listed in the HONEST block at the top of each file.
