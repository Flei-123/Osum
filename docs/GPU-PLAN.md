# GPU plan v2: from CPU composition to Firefox on the GPU (30.11.2026)

Goal (Boss): Firefox and the whole graphics path (compositor `wmd`, `wayd`, fUi drawing, blur, shadow, start menu) run on the GPU instead of software.
Older analysis (options, risks, Task Manager columns): `docs/GPU-OPTIONS-2026-10.md` (21.10.2026). This file is the staged plan with gates.

Tags: **[measured]** = a gate or run of this round proves it. **[documented]** = existing repo doc, report or project metric. **[memory]** = general knowledge (Mesa, Intel, VirtualBox), not checked here: verify before relying on it.
Effort = person-weeks (pw), a judgement, not a measurement; S = days, M = 1-2 pw, L = 3-8 pw, XL = 8+ pw.

## 1. Inventory with numbers

| Area | State | Evidence |
|---|---|---|
| Display paths | virtio-gpu 2D (`kernel/drv/gpu/vgpu/vgpu.fi` 1960 lines), VMSVGA 2D (`vmsvga.fi` 1671), Bochs VBE, UEFI GOP | [documented] `docs/GPU-STATUS.md`; gates vgpuheads 17/0, vgpuext 22/0, vmsvga 46/0, vmsvgaresize 31/0 |
| Intel display (HP HD 620, Gen9.5, 8086:5916) | native: EDID over AUX, same-mode, plane flip, GGTT, double buffer. 4249 lines `lib/gpu/intel` + 2151 lines `kernel/drv/gpu/intel` | [documented] `docs/INTEL-GPU.md`; gate `intelgpu` 1392/0 (host model + mutants); EDID read and plane flip proven on the real HP |
| Intel engines | BCS blitter, execlists, reset, PPGTT (3-level, 32-bit) and RCS batch parsing exist as models/libraries. On silicon: 3 BCS submits finish (0 hangs) but **no pixel arrives** (`blit_status=6`); PPGTT context fix is a hypothesis | [documented] roadmap r27/r433/r612, report 29.11. HP has been unstable since the 29.11. trial |
| Dell (DELL-ORIENTOS) | Intel **HD 4600 = Haswell, Gen7.5** (only `beam` reads it; intelgpu words not active). Gen9 code does **not** apply (ring-buffer submission, other display registers) | [documented] Dell report 29.11.; [memory] Gen7.5 differences |
| DRM layer | `kernel/gfx/drm` 4063 lines: dumb buffers, KMS, atomic, planes, PRIME, syncobj, render node. **No 3D submission ioctl of any driver** (no i915, no virtio-gpu uAPI) | [documented] `docs/DRM.md`; gates drm 25/0, ext 68, atom 74, libdrm modetest |
| virgl (QEMU) | kernel-internal: capset, context, CLEAR, DRAW, fences (`vgpu3d*.fi`, gate `vgpu3d` 17/0). **New this round:** composition of 4 layers with alpha (`vgpu3dcomp`, section 5) | [measured] |
| Software 3D | SWR rasterizer 1589 lines (31.8 ms/frame 1240x720 on 1 core), SPIR-V front-end 3682 lines (36/0), Vulkan ICD `lib/vulkan` 2893 lines (34/0). fUi zoo page on our ICD vs CPU: mean abs diff 3.62 (goal <= 1.0) | [documented] project metrics |
| Compositor | `wmd` (ring 3, 2068 lines) composes shared window buffers incl. shadow, frame, title bar (gates shadow 14/0, chrome 17/0); kernel `wm.fi` + `wm/*.fi` (22k lines) is the fallback. All blending/copying is CPU | [documented] `docs/COMPOSITOR.md` |
| Wayland | `wayd` (2766 lines): `wl_shm` only. **No linux-dmabuf, no EGL** | [documented] |
| Firefox | `xfx` package, software rendering, window painted through `wl_shm` sub-surfaces. Scroll interval median 36 ms (was 65), target 16 | [documented] KNOWLEDGE 30.11.; gate `tools/linuxapps/fxscroll.sh` |

**Honest summary:** no real GPU executes any OrientOS work today except virgl in QEMU (new). The first GPU-executed composition is therefore QEMU/virgl; the Intel path is further away than the roadmap text suggests (no pixel proven yet).

## 2. What "Firefox with hardware GL" really needs

Chain **[memory]**: Firefox WebRender -> EGL + GL 3.3 / GLES 3.0 (Mesa) -> libdrm -> kernel DRM render node with the **vendor uAPI** (i915/xe, amdgpu, virtio-gpu) -> GPU. Mesa speaks the vendor uAPI, so an own driver alone is not enough:
- **virgl (QEMU only):** Mesa `virgl` gallium driver needs the virtio-gpu DRM uAPI (GETPARAM, GET_CAPS, RESOURCE_CREATE, MAP, TRANSFER_TO/FROM_HOST, EXECBUFFER, WAIT, CONTEXT_INIT). Smallest step; our kernel already speaks the virtio-gpu 3D wire protocol (this round).
- **Intel HP (Gen9.5):** Mesa `iris` needs an i915-compatible uAPI (GEM create/mmap, EXECBUFFER2 with softpin, contexts, GETPARAM/QUERY, syncobj, full PPGTT 48-bit) on top of **our** engine driver (RCS context, PPGTT 4-level, hang recovery). Importing Linux i915 through linuxkpi is not realistic: 397k lines (report 20.11.). Mesa needs no LLVM for iris, but a C++ runtime, libdrm, expat, zlib, zstd and a Python/meson build **[memory]**.
- **Compositor/Wayland:** `wayd` must offer `zwp_linux_dmabuf_v1` (buffers from GEM/PRIME, which `drmprime.fi` already maps to shm objects) so the EGL Wayland platform and Firefox's `gfx.webrender.all` can present GPU buffers; today only `wl_shm` exists.
- **Fallback is automatic:** Firefox falls back to software WebRender when EGL/GL init fails **[memory]**, so every stage can ship behind a switch.

Decision for roadmap r713 (own driver vs Mesa): **both, in order.** Own native driver for display, blits and the compositor quad (cheap, already started); Mesa on top of a uAPI layer for GL/Vulkan/Firefox (the only realistic route). No own EU shader compiler for general Vulkan; hand-assembled EU kernels only for the compositor (assembler exists: r807).

## 3. Stage plan with gates

| Stage | What | Gate (new unless noted) and metric | Effort |
|---|---|---|---|
| **S0** done | virgl composition in the kernel behind word `vgpu3dcomp`: 4 layers (2 opaque, 2 alpha), 24 frames of a moving window, textured quads + blend state, readback == CPU reference | `tools/vgpu3d/comp.sh` **19/0** incl. 3 counter-proofs; A/B in section 5 | done |
| **S1a** | virtio-gpu uAPI in our DRM render node: RESOURCE_CREATE, TRANSFER_*, EXECBUFFER (virgl command stream from ring 3), WAIT, fences; backing = shm pages (scatter list) | `tools/drm/virtgpu.sh`: ioctl-level test in musl C; draw list == `vgpu3dcomp` result; counter-proof: bad resource id refused, closed fd reaps resources | 4-6 pw |
| **S1b** | `wmd` composes through the render node (word `wmdgpu`, default off): window buffers = virgl resources, per frame one EXECBUFFER, scan-out = 3D resource | `tools/comp/gpucomp.sh`: desktop scene screenshot == CPU path (<= 2/channel, no blur), A/B guest cycles per frame while dragging a window **<= 1/10** of the CPU path, counter-proof `nogpucomp` | 3-4 pw |
| **S1c** | Intel BCS opaque-blit offload for window interiors (BCS has no alpha blend **[memory]**; translucent chrome stays CPU). Needs r27/r433: one pixel proven on the HP first | `tools/intelgpu/hpselftest.sh` `blit_status 7`; HP A/B: CPU % while dragging (r806) | 3-4 pw + HP time |
| **S1d** | Intel RCS textured quad + blend with a hand-assembled EU kernel (r28/r119/r608/r808): RCS context image (~22 pages), 3DSTATE_* encoders, PPGTT batches, PIPE_CONTROL/TLB flush | model gate (extends `intelgpu` rcs rows) then HP self-test: composed 4-layer scene == CPU reference on silicon | 8-12 pw |
| **S1e** | Vblank IRQ and flip pacing (r29/r609); Dell HD 4600 (Haswell) is a separate port, **not before S1d works on the HP** | HP FRMCOUNT/FLIPCOUNT pacing; Dell: new gate | 2-3 pw; Dell 12-20 pw |
| **S2** | fUi effects as shaders: separable blur (multi-pass draws), shadow, glass on virgl via TGSI; later the same SPIR-V through our ICD executor | `tools/comp/gpublur.sh`: start menu blur 640x416 == CPU blur (<= 2/channel), cold-blur frame <= 16 ms on a real GPU host; ICD parity diff 3.62 -> <= 1.0 (r33) | 3-4 pw (virgl); EU path in S1d |
| **S3a** | Mesa `virgl` + EGL (Wayland platform) built for musl, `wayd` linux-dmabuf | `tools/gl/egl.sh`: `eglinfo` shows the virgl renderer, `es2gears`-like test 60 frames, readback == reference | 8-12 pw |
| **S3b** | i915-compatible uAPI over our Gen9 driver + Mesa `iris` at the HP | `es2gears` on the HP, `GL_RENDERER` = Mesa Intel HD 620 | XL, 30+ pw (after S1d) |
| **S4** | Firefox with `gfx.webrender.all` (virgl first, iris later) | `about:support` says WebRender (hardware); `fxscroll.sh` median **<= 16 ms**; F7 gates stay green; 1 h without crash | 4-6 pw per target |

Order: S1a -> S1b -> S2 -> S3a -> S4(virgl) on QEMU; in parallel the HP line S1c -> S1d -> S1e -> S3b -> S4(iris). Every stage keeps the CPU path as default and as fallback (a word per stage), so a failing GPU never costs the desktop.

## 4. What is possible where

| Target | Display today | GPU composition | Firefox hardware GL |
|---|---|---|---|
| QEMU virtio-gpu-gl (host GL; here llvmpipe on the build server, a real GPU on a dev machine) | virtio-gpu 2D | **yes, proven (S0)** | S3a via virgl (QEMU 7.2 + virglrenderer 0.10.4 here; Venus/Vulkan needs a newer QEMU **[memory]**) |
| VirtualBox VMSVGA (the Boss's laptop, VBox 7.2.22 on Windows) | VMSVGA 2D (FIFO UPDATE/RECT_COPY/cursor); `vmsvga.fi` knows no 3D capability | **not yet.** SVGA3D exists in VirtualBox with "Enable 3D Acceleration" on VMSVGA (VBox 7.1 manual: Direct3D 9 for Vista/7 guests, D3D 11.0/11.1 for Windows 8+ guests depending on the host, marked experimental; 3D only with VMSVGA, not VBoxVGA) | no Mesa path unless the device offers guest-backed objects (vmwgfx/svga) **[memory]**; VirtualBox has no virgl |
| HP (HD 620, Gen9.5) | native display | BCS blit after r27; RCS quad after S1d | needs S3b |
| Dell (HD 4600, Haswell) | firmware framebuffer | none; separate Gen7.5 port | none before the HP works |
| Boss PC (NVIDIA GA106), laptop FLEI-ONE (AMD) | firmware framebuffer / VM host | not planned (firmware, size) | not planned |

**VirtualBox, honest answer:** SVGA3D commands are possible in principle (define context/surface/shader, draw, present over the FIFO or command buffers; guest memory via GMR), but (a) our driver uses none of it today, (b) which level the host exposes (legacy DX9-class with SM2/3 shader bytecode, or DX10-class with DXBC shaders and guest-backed objects) is **unverified** and decides everything: legacy needs an SM2/3 shader assembler (our SPIR-V/SWR IR could target it), DX10-class needs DXBC (much larger), (c) the device is a private interface documented only by the VMware SVGA headers and the VirtualBox sources **[memory]**. Plan: step V0 (S, 1-2 days): read-only probe that prints `SVGA_CAP_3D`, `SVGA_REG_3D_HWVERSION` and the GB-object capability from the real VM (the `caps=` word already exists in the boot line) via `vbtest`; step V1 (L, 10-16 pw) only if V0 shows a usable level **and** S1b is green. Until then VirtualBox keeps the CPU path, made cheaper by reducing copies (wayd sub-surface blit: scroll 65 -> 36 ms).

## 5. Measured this round (S0, `tools/vgpu3d/comp.sh`)

Scene: 512x256 target, 4 layers (opaque background, opaque window, translucent window alpha 160, window with alpha ramp), one window moves 4 px per frame for 24 frames, damage = old + new rectangle. QEMU 7.2.22 `virtio-gpu-gl-pci`, host GL = Mesa llvmpipe under Xvfb (CPU), KVM, 1 vCPU. Cycles are TSC cycles per frame.

| Quantity (TSC cycles per frame) | Value |
|---|---|
| GPU result vs CPU reference after 24 frames | 131072 pixels, **0 above tolerance 2**, max channel diff 2 (host blend rounding) |
| CPU path: compose the damage rectangle in the guest | ~6.3-7.6 M |
| GPU path: guest CPU builds the draw list | ~16-20 k (**~350-440x less guest CPU**) |
| GPU path: unfenced submit, round trip to QEMU | ~340-440 k |
| GPU path: synced frame (submit + 1x1 readback, the host has really finished) | **~1.1 M** (about 6x faster than the CPU path, although the host GL is software llvmpipe) |
| GPU path: fenced frame | ~22 M (constant: QEMU retires non-empty fences from a ~10 ms timer) |
| Empty fenced submit | ~85-105 k (so the 22 M is polling, not rendering) |

Reading: the GPU path removes almost all **guest CPU** work and is also faster in wall time to completion (synced), even with a CPU-based host GL; real GPU hosts must be measured on a dev machine (S1b gate runs on any host with GL). A client must not wait on a fence per frame in QEMU (10 ms quantum): S1b needs asynchronous fences or a poll-free completion (readback sync or fence callback). The CPU baseline is a straightforward scalar Firn loop plus `rep movs` for opaque rows, not the tuned `wm.fi` row routines, so the gain against `wm.fi` will be smaller.

**Finding:** virglrenderer 0.10.4 **ignores the `alpha_blend` flag of `VIRGL_CCMD_BLIT`**: layers blitted with the flag came out as plain copies (pixel = source, alpha 0xA0 kept) with and without scissor. Alpha composition therefore uses draw calls (textured quad, blend state SRC_ALPHA/INV_SRC_ALPHA), which is also what Mesa-virgl will emit in S3a. Opaque layers could use blits.

Pitfalls found (for the next worker): virgl resources are sampled in memory row order (no Y flip) when created without the Y_0_TOP flag; the kernel has no float support, so quad coordinates are built as IEEE bits from dyadic fractions (power-of-two layer and target sizes: `vgpu3dquad.f32_bits`); the cmd buffer holds 1016 dwords per SUBMIT_3D; a second virgl context needs its own handles (`vgpu3dcomp` uses ctx 2, `vgpu3d` ctx 1).

## 6. Roadmap mapping (group GPU/Grafik)
New items: r920 S0 (done), r921 S1a, r922 S1b, r923 S2, r924 S3a, r925 S3b, r926 S4, r927 V0 (VirtualBox probe), r928 Dell HD 4600 port.
Existing items reused, not duplicated: r3 umbrella; r27/r433/r612/r805 = prerequisite of S1c; r806 = S1c; r28/r119/r608/r808 = S1d; r29/r609 = S1e; r611 = present through flip; r31 = DRM rest (needed by S1a); r32 = S3a/S3b/S4 (corrected: no i915 via linuxkpi); r33 = S2 ICD parity; r34 = virgl in QEMU; r35 = compositor leftovers; r713 = decided in section 2 (done).

## 7. Stage 1 status (30.11.2026, worker gpu-compositor)

| Step | State | Evidence |
|---|---|---|
| S1b-1 compositor core in the kernel (word `wmdgpu`, default off) | **done** | `tools/gpucomp/run.sh` 14/0 **[measured]**: 5 window layers of odd sizes (one clipped, one moved through the left edge), 800x600, 480000 pixels GPU == CPU row copy, 0 differ, max channel diff 0; counter-proofs `wmdgpunoup`, `wmdgpushift`, 2D device, no word |
| S1b-2 wmd observer on the live desktop (`wigapp=/bin/wmd,gpu=1`) | **done** | `tools/gpucomp/desktop.sh`: syscalls `CP_GPU_OPEN/FRAME/READ/STAT` (root, `WM_COMP`), shared window buffers attached as scatter-list backing, GPU picture == wmd software composition on the judged client interiors (opaque pixels below the caption band): 0 differ over 70 cycles, 17.3 M pixels judged, largest area 459136 px (file manager open); controls noup 780804 and shift 1130181 differing pixels, no word: `CP_GPU_OPEN` refused |
| S1b-3a damage-driven upload (boxes instead of whole layers) | **done** | `tools/gpucomp/run.sh` 20/0 **[measured]**: two odd-sized repainted rectangles uploaded as boxes (offset + stride) == CPU reference, 0 differ; word `wmdgpunodmg` leaves 4714 pixels stale; `desktop.sh` section 1: 0 differ over 17.8 M judged pixels, uploads sent 3.7 % of the bytes a per-frame full upload would send; baseline word `wmdgpufull` (old behaviour) also exact |
| S1b-3b alpha blend of window layers | **done** (boot probe) | probe phase `alpha`: ramp 0..254 over 120000 pixels == CPU blend, max channel diff 1 (tolerance 2); the same layer drawn with the copy state leaves 91053 pixels wrong. Live desktop never sets the flag yet (r935 note) |
| S1b-3c compose only the damaged area, S1b-3d present through scan-out + async fence, S1b-3e chrome/shadow as textures | open | roadmap r936, r937, r938 (r932 stays the umbrella) |

Measured (QEMU KVM, host GL = llvmpipe, 1 vCPU), TSC cycles per frame: wmd row copy (`fui.comp.copy_row`) 525-590 k; GPU command build in the guest 22-24 k (**~22-26x less guest CPU**); GPU submit round trip 331-443 k; GPU frame complete on the host (synced) 2.0-2.3 M, i.e. **slower than the CPU copy in wall time** because the host renders in software and the readback syncs; live desktop: `CP_GPU_FRAME` incl. full upload of 2 layers and sync median 13.1 M cycles vs wmd CPU compose 1090 us. A real GPU host is needed for a wall-time verdict.

Limits found: (1) only opaque copy; client pixels with alpha != 255 are blended by the kernel, so judged pixels are restricted to alpha 255; chrome, shadows and the caption strip stay CPU in wmd. (2) wmd's CPU observer compares against `/dev/fb`; with a virtio-gpu scanout this oracle was red for chrome windows (not caused by `wmdgpu`), therefore the GPU judge compares against wmd's own software composition `sb`. (3) The command buffer holds 254 backing runs, a window buffer with more physical runs is refused (`ST_FAILS`).

## 8. Damage-driven upload and alpha (30.11.2026, worker gpu-compositor-2)

How it works: clients tell the window manager what they drew (`WM_DAMAGE` rectangle, `WM_FLUSH` whole window). `wmcpath.damage_rect` and `wmcpath.flush_win` note this per window index in `vgpu3dwmdmg` (union rectangle or "full", all under the `L_GUI` lock of `sys_wm`, so no atomics). `CP_GPU_FRAME` calls `sysgpu.refresh` per listed layer: a freshly bound layer is uploaded whole, otherwise only the noted box goes through `TRANSFER_TO_HOST_3D` (`vgpu3dwmres.transfer_box`: box x/y/w/h, offset = (y * width + x) * 4, stride = width * 4). A window that only moves is not content damage (`move_win` calls `damage_win`, which is not hooked): zero upload while dragging.

Measured (QEMU KVM, host GL = llvmpipe, 1 vCPU):

| Quantity | Value |
|---|---|
| Boot probe: bytes of two box uploads vs two full layers | 18856 of 705148 (2.7 %) |
| Boot probe: cycles of the two box uploads vs the two full uploads | 370700 vs 3242712 (8.7x less) |
| Live desktop, 70 cycles: bytes sent vs full layers every frame | 15.8 M of 430.7 M (3.7 %, 76 uploads; first run 15.8 M of 426.4 M) |
| Live desktop: `CP_GPU_FRAME` median incl. host sync, damage-driven vs `wmdgpufull` | 4.3 M vs 13.8 M cycles (3.2x faster); first run 4.6 M vs 18.3 M (4.0x); host is llvmpipe, runs share the server |
| Live desktop: all upload cycles over the 70 cycles | 75 M vs 707 M (first run 69 M vs 1033 M) |
| Judge (GPU == wmd software composition, opaque client interiors) | 0 differ in all four positive runs (17.8-19.1 M pixels each) |
| Controls | `wmdgpunodmg`: 14759 / 15289 stale pixels; `wmdgpunoup` 780748; `wmdgpushift` 1579727 |

Pitfalls for the next worker: (1) a content writer that neither calls `damage_rect` nor `flush_win` leaves the GPU layer stale (kernel `fill`/`text` need the app's `WM_FLUSH`; kernel-drawn terminal windows are not shm layers). The judge catches this only while the scripted desktop changes the pixels, so new window kinds need a desktop run. (2) `ITEM_ALPHA` is bit 32 of the slot word of a compose item; the slot mask is 32 bits. (3) `vgpu3dwmtest` now only holds the fixtures and the scene phase; the damage and alpha phases live in `vgpu3dwmdmgtest`, the entry point in `vgpu3dwmprobe` (no import cycle). (4) `desktop.sh` takes `GPUCOMPDESK_SECTIONS="gl nodmg ..."` to run sections in parallel heavy jobs.

## 9. Damage-limited composition and scan-out present (30.11.2026, worker gpu-stufe-1b)

| Step | State | Evidence |
|---|---|---|
| r936 compose only the damaged box | **done at probe level, live path opt-in and open** | `tools/gpucomp/run.sh` 34/0 **[measured]**. `vgpu3dwm.compose_box` clips every quad to the box (`vgpu3dwmclip`) and skips the CLEAR when one opaque layer covers the box; otherwise it falls back to the full composition (counter `fallback`). Probe: 9435 pixels composed instead of 719440 (76x fewer), result == CPU reference exactly; two box frames synced 1.02 M vs full frame 2.13 M cycles (3.3x under load). Controls: `wmdgpuclipbad` (box 2 px short) leaves 400 stale pixels; `wmdgpunoclip` composes 1438880 pixels, 0 box frames |
| r936 live desktop (`sysgpudmg` tracker: content damage, geometry old+new, order change = full frame, idle frames skipped) | **opt-in word `wmdgpuclip`, not exact yet** | 70 cycles: 5.70 M composed pixels vs 103.97 M with a full composition per frame (18x fewer); median frame 2.12 M vs 3.85 M cycles. But 33.4-33.5k pixels differ in 3 of 70 cycles (a ~11.1k px popup at 1100,60: gpu #F1F5F9, wmd #FFFFFF); reproduced in two runs, the full-composition baseline had 0. Default `wmdgpu` therefore composes fully each frame as before; roadmap r950 |
| r937 present through the scan-out | **protocol done, async fence open** | word `wmdgpuscanout`: `vgpu3dwmpresent` sends SET_SCANOUT(resource 0x50) once and RESOURCE_FLUSH per frame instead of the 1x1 readback sync. Host trace (`-trace virtio_gpu_cmd_set_scanout/res_flush`) proves the bind and 9 flushes equal to the guest's 9 presents; target unchanged (bad=0). Counter-proof `wmdgpupresentbad` binds 0x7777: the trace shows it. **QEMU 7.2.22 + virglrenderer 0.10.4 accept an unknown resource id silently** (response OK), so the control is read at the host trace, not at the response. Present is **not cheaper** than the readback sync on this llvmpipe host (5.2 M vs 0.78 M, 12.4 M vs 5.9 M under load, 1.2 M vs 1.9 M in a third run: the flush makes the host redraw its window); a real GPU host must measure it. Async fences need a multi-slot command ring in `vgpu.fi` (`command_rsp` spins on one buffer pair): roadmap r951 |
| r938 chrome/shadow as textures | **not started** | design in roadmap r952 |

Pitfalls: (1) `compose_box` without CLEAR is only valid when an opaque layer covers the box; the live list holds window client areas only, so moves and closes mostly take the fallback. (2) `vgpu3dwm.fi` is 480 lines: split (roadmap r953). (3) The desktop gate has sections `clip` and `clipbad` (opt-in, `GPUCOMPDESK_SECTIONS=clip`) for r950; they are not in the default list.

r950 diagnosis (30.11.2026, worker gpu-r950): the bad frames are event frames only. In 4 diagnosed clip runs every failing frame (3 per run) had two damage boxes (widget box 1092,16-1264,140 plus a second box); 6 of 10 two-box frames failed, 0 of about 130 one-box frames. The differing pixels always lie in x 1092-1263, y 60-139 (the RAM and CPU widget cards of the desktop window, id 10): GPU shows #F1F5F9 (the wallpaper gradient colour under the cards), the shared buffer read right after the frame and wmd's software composition show white. Upload count and bytes (2 uploads, 86072 bytes) and the boxes are identical in failing and passing two-box frames; the next frame is correct again. Ruled out by measurement: (1) vertex buffer overwrite between boxes (per-frame distinct VBO offsets, 12288-byte buffer: still 3 bad frames); (2) the wallpaper flush before the widget paint (`fleck` without flush in shared mode: still 3 bad); (3) a short client repaint race (judge retry after 60 ms with a fresh software composition: the second GPU frame is skipped, the stale region stays until the next damage note). `wmdgpufull` also showed one 68-pixel mismatch in one run, so the judge is exposed to client repaint timing in every mode. Open: log `wmcpath.damage_rect`/`flush_win` notes against `vgpu3dwmdmg.take` around the event frame (patch with the per-frame window list, box list and pixel probe: reports/w-gpu-r950-diag.patch in the project knowledge base).
