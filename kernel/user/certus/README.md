# kernel/user/certus

Stages the Certus browser (a separate repo) and compiles it into one static OrientOS ELF. The sources are the commit
in `tools/certus/certus.revision`, unpacked by `tools/certus/source.sh`; raise that commit to ship a newer browser.

## Entry point

    CERTUS_TREE=<certus source dir> /root/jarvis/bin/heavy bash kernel/user/certus/build.sh [out.elf]

Callers: `tools/loader/build.sh` (gate image), `tools/store/builders/certus.sh` (store package), `tools/certus/ensure.sh`
(build cache for the desktop images). A cold build takes about a minute.

## What the build does

1. Reads Certus' own Firn pin (`firn.toolchain` of the Certus sources) and uses that compiler as `FIRN_VERSION`.
2. Lays out the `rt`/`std` support trees with `tools/osum/support.sh` of the Certus tree (`CERTUS_SUPPORT` overrides).
3. Stages the Certus `lib/*`, the OrientOS host (`fuiapp/host/*` flattened into one `host` package), `uikit`, `uitheme`,
   `libc`, and the OS backend `lib/window/osum.fi`.
4. `entkern.py` replaces inline `asm` (the syscall door) with the externs of `sysstub.s`; `inlineconsts.py` and
   `lowerintrinsics.py` fold constants and intrinsics the OS profile cannot take.
5. `splitstems.py` separates the OrientOS-owned closure from the Certus closure: modules with the same leaf name but
   different content are copied as `osa/osa_<name>.fi` (Firn names modules by leaf), OrientOS-owned helpers in
   `uikit/` and `fuiapp/` become plain top-level modules. It resolves OrientOS imports against the OrientOS pin
   (`firn.toolchain` of this repo), everything else against the Certus pin.
6. `qualifyaliases.py` renames re-exported type aliases (firnc workaround, see its header).
7. `firnc` compiles `certus_main.fi`, `ld` links it with `sysstub.s` and `shims/no_loader.s` (no `dlopen` in a static
   program) at the user image base.

## Traps

- Never write into a toolchain: `fui` etc. are symlinks into `~/.firn/versions/*`; splitstems replaces links, it does
  not write through them.
- `merge-stems.txt` lists the leaf names that really are the same module on both sides (vec, rt, io, ...).
- `as` segfaults once in a while: run the build again.
- Environment: `CERTUS_REPO`, `CERTUS_REV`, `CERTUS_TREE`, `CERTUS_SUPPORT`, `CERTUS_BUILD_DIR` (keep the staging tree), `CERTUS_FIRNC`,
  `CERTUS_DBG_OUT` (copy of the unstripped ELF), `FIRN_VERSION` (override the Certus pin).

## Tests

`tools/certus/run.sh` (build, ELF checks, page, JavaScript, time to picture, soak, store install, and section 10:
mouse click, maximise, scale, tab strip), `tools/certuspkg/run.sh` (package).
