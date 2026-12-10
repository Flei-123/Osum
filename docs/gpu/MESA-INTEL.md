# Mesa on Intel GPUs (iris for the HP, crocus for the Dell)

**Superseded decision (10.12.2026):** `docs/GPU-PLAN.md` v3 section 6.1 moves Intel engines and 3D to Linux i915
over linuxkpi (native display stays); option A below is kept as history and register reference.

Status 2026-12-03. Goal: desktop and GL apps render on the Intel GPU through Mesa
instead of the CPU, on the HP (HD 620, Gen9.5 Kaby Lake) and the Dell (HD 4600, Gen7.5 Haswell).
Tags: **[measured]** = checked with a tool in this repo or on this server, **[source]** = read in
Linux 6.12 (`/root/lkpi-src/tree612/linux-6.12.101`), **[knowledge]** = from memory of Mesa/i915,
not yet checked against a Mesa tree on this server.

## 1. What Mesa needs from the kernel

Mesa's Intel drivers talk to the i915 uAPI through libdrm; they do not care who implements it.

| Area | iris (Gen8+, HP) | crocus (Gen4-7.5, Dell) |
|---|---|---|
| Buffers | GEM_CREATE(_EXT), GEM_MMAP_OFFSET (or GEM_MMAP), SET_DOMAIN, SET/GET_TILING, GEM_WAIT, GEM_BUSY, MADVISE, PRIME | same set **[knowledge]** |
| Submission | EXECBUFFER2 with softpin (`EXEC_OBJECT_PINNED`, 48-bit addresses), NO_RELOC, BATCH_FIRST, HANDLE_LUT, FENCE_ARRAY | EXECBUFFER2 with **relocations** (no softpin), legacy ring buffer **[knowledge]** |
| Contexts | CONTEXT_CREATE_EXT/DESTROY, SETPARAM (priority, recoverable), per-context full PPGTT | HW context via MI_SET_CONTEXT on RCS, aliasing PPGTT **[knowledge]** |
| Queries | GETPARAM (CHIPSET_ID, REVISION, CS_TIMESTAMP_FREQUENCY, HAS_EXEC_SOFTPIN, ...), QUERY ENGINE_INFO / TOPOLOGY_INFO, REG_READ (timestamp) | GETPARAM, REG_READ **[knowledge]** |
| Sync | DRM syncobj (core, `kernel/gfx/drm` already has it) + sync_file | same |
| Firmware | none required: Gen9 runs with execlists, GuC/HuC optional | none |

The DRM core pieces (render node, PRIME, syncobj, dumb buffers) already exist in
`kernel/gfx/drm` (see `docs/DRM.md`); the vendor part is what is missing.

## 2. Options

### A. Own i915-compatible uAPI in Firn on top of `lib/gpu/intel` (chosen)

- Reuses what exists **[measured]**: modeset, DP-AUX EDID, plane flip, GGTT writer, PPGTT
  page tables (`ppgtt.fi`), forcewake, ring, LRC images, ELSP/CSB, engine reset, BCS blitter,
  render batch walker/encoders, all covered by host oracles with mutants (`tools/intelgpu/run.sh`).
- Scope is bounded by what Mesa calls, not by what i915 supports: one GPU generation per
  backend, ~25 ioctls, no legacy display uAPI, no GVT, no perf/OA, no GuC.
- Fits the kernel rules: small modules, English why-comments at register values, an oracle per
  module, no foreign runtime inside the kernel.
- Risk: every hardware quirk must be found by us (workaround lists). Mitigation: take the
  relevant Linux workaround tables per engine (`gt/intel_workarounds.c`) as data, with the Linux
  name as the comment, and verify each on the HP.

### B. Linux i915 through linuxkpi (like lkpi-iwlwifi)

- Size **[measured]**: `drivers/gpu/drm/i915` in Linux 6.12 has 340,429 lines of C (without
  headers). The WLAN port (iwlwifi, 67 units) already needed hundreds of shim symbols and is
  still not finished.
- i915 pulls in large parts of the Linux DRM and MM core (drm_mm, dma-resv, dma-fence,
  drm_syncobj, drm_atomic, i2c, backlight, ACPI opregion, runtime PM, workqueues, RCU,
  shmem/page cache, mmu_notifier for userptr). Each needs a faithful shim, and our own
  `kernel/gfx/drm` would be duplicated by the Linux one **[knowledge]**.
- Display ownership would move to Linux code; the native modeset/flip path that works on the
  HP would have to be dropped or would fight i915 for the hardware.
- Every Linux update means re-porting a fast-moving driver.
- Benefit: complete hardware coverage including Gen7.5 and all workarounds, once the shim runs.

### Decision

**Option A.** Reasons:

1. **Effort:** A needs the subset Mesa uses (estimate 30+ person-weeks for iris on Gen9, r925);
   B needs a shim for most of the Linux DRM/MM core before the first ioctl works, plus ongoing
   rebases. The WLAN port shows the shim cost is high even for a smaller driver.
2. **Cleanliness:** A keeps one DRM core and one display path; B duplicates both.
3. **Maintenance:** A changes only when Mesa's uAPI use changes (rare, additive); B follows
   i915 churn every release.

Linux i915 stays the **reference**: register values, context layouts and workaround lists are
taken from it and cited in comments.

The Dell (Gen7.5) is a **separate backend** under the same uAPI: Haswell has no execlists, so
submission is the legacy ring buffer with MI_SET_CONTEXT, aliasing PPGTT and relocations; Mesa
uses crocus instead of iris. Gen9 engine and display code does not carry over (r928). It starts
after iris runs on the HP.

## 3. Stages

| Stage | Content | Gate |
|---|---|---|
| **E1a** (done 3.12.) | Engine class registry (`engclass.fi`: base, forcewake well, reset domain, context image, context size for BCS/RCS); Gen9 RCS context image after Linux `gen9_rcs_offsets` (171 dwords, 22-page context, `lrc.init_rcs`); RCS pool layout (`rcspool.fi`); execlists submit of MI_NOOP/MI_STORE_DWORD + seqno fence on RCS in the software model, which drops register writes to a sleeping render well | `tools/intelgpu/run.sh` (oracles `rcsctx`, `rcsrun` + mutants) |
| **E1b** | Kernel word `intelgpurcs`: map the RCS pool in GGTT, MMIO write policy for the RCS registers, run MI_NOOP + MI_STORE_DWORD + fence at boot, report in `/proc/intelgpu` (`rcs_status`, `rcs_seqno`); QEMU gate proves "no device" and no regression; HP run over the bridge | `tools/intelgpukernel/run.sh`, HP serial/proc line |
| **E2** | GEM objects in the DRM render node: create, mmap (WC), GGTT/PPGTT bind, busy/wait; GETPARAM and QUERY ENGINE_INFO with the HP values | musl-C test like `tools/drm/virtgpu.sh` |
| **E3** | EXECBUFFER2 with softpin on a per-file context with full 48-bit PPGTT, syncobj in/out fences, hang recovery per context | C test: store-dword batch from ring 3, fence wait |
| **E4** | Mesa iris build for musl (like `tools/mesa/build.sh`); iris loads, `GL_RENDERER` = Mesa Intel HD Graphics 620 | `es2gears` on the HP (r925) |
| **E5** | crocus backend for Haswell (ring buffer, MI_SET_CONTEXT, relocations) | `es2gears` on the Dell (r928) |

Every stage keeps the CPU path as default; GPU use is opt-in per boot word until the HP gates
are green.

## 4. Findings from E1a

- Gen9 forcewake is per well **[source]**: the render ring registers (0x2000-0x2fff) need
  FORCEWAKE_RENDER (0xa278, ack 0xd84); the blitter uses 0xa188/0x130044. Before E1a the engine
  setup always took 0xa188, so on silicon RCS register writes would have been dropped.
- Linux `gen9_xcs_offsets` also ends with the 44-register engine-state block **[source]**; our
  BCS image (`lrc.init_xcs`) stops after block 3 (69 dwords). With RESTORE_INHIBIT this is
  harmless for a single context, but it should be aligned before contexts are switched.
- The render context is 22 pages **[source]** (`GEN9_LR_CONTEXT_RENDER_SIZE`); the hardware saves
  the 3D state there on every switch-out, so the pool places the context last.
