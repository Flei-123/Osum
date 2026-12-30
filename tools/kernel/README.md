# tools/kernel

Host-side helpers around the kernel build and the kernel gate.

- `run.sh` -- the `kernel` gate (boots the kernel in QEMU and proves the basics).
- `memmap.py [kernel-dir] [-v]` -- checks the kdata map: every `*_OFF` region of the listed kernel files must sit
  in a known map (`REGIONS`, the `*_PIECES` sub-maps) without overlap, or be listed in `NO_KDATA` (constants whose
  `_OFF` suffix is not a kdata offset). Default dir is `kernel/` next to this script; exit 0 = no collisions.
  Called by many gates (`aesni`, `aml`, `k11`, `k16`, `k17`, `hv`, `vault`, ...); several grep this file for their
  region name, so keep region names stable.
- `symtab.py`, `syscalls.py`, `stampobj.py` -- symbol table, syscall table and object stamping for the build.
- `pack.sh`, `packkernel.py` -- the compressed, self-unpacking image of a product kernel (`boot/unpack`). Gate: `kernelpack`.
- `recommit.sh` -- the same product kernel under another commit, for update gates.
- `buildcache.sh` (+ `buildcache-test.sh`) -- content-addressed cache for the two Firn compile steps of the kernel and for the
  object of every user program. Both are keyed by the files the compiler read (dependency manifest). Gate: `kbuildcache`.
- `firnc-cached.sh` -- the `$FIRNC` of `tools/lib/firnenv.sh`: `firnc -c` for a program goes through that cache, every other call
  straight to the compiler.  Gate: `progcache`.
