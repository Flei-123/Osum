# Mesa plan: the shortest way to a GPU for Firefox (30.11.2026)

Question (Boss): which Mesa route is shortest so that Firefox (WebRender over GL/EGL under `wayd`) uses the GPU? Routes: (1) Mesa `virgl` against our virtio-gpu/DRM in QEMU, (2) `iris` for the HP's Intel HD 620, (3) `zink` over our Vulkan.

Tags: **[measured]** = measured or run in this round (commands in section 7). **[documented]** = existing repo doc or project metric. **[web]** = read from the linked source today. **[memory]** = general knowledge, not checked here: verify before relying on it.
Effort = person-weeks (pw), a judgement, not a measurement.

## 1. Answer

| | Route | Shortest to first measurable result | Helps the real machines (HP, Dell) | Effort to "Firefox on GPU" | Risk |
|---|---|---|---|---|---|
| **1** | Mesa `virgl` on our render node (QEMU virtio-gpu-gl) | **yes** (only route that needs no new silicon bring-up) | **no** (VMs on a host with GL only) | 12-18 pw | medium |
| 2 | Mesa `iris` on the HP (Gen9.5) | no | **yes** (HP; Dell = Haswell needs `crocus` and a separate ring-buffer port, +12-20 pw) | 30+ pw, after S1d | very high |
| 3 | Mesa `zink` over our Vulkan ICD | no | no (our ICD is a CPU rasterizer) | 20+ pw, zero GPU gain | high |

**Recommendation:** route 1 first, because 80 % of its work is shared with route 2 (render node + GEM + PRIME dma-buf fds + sync fds + sysfs device info + `zwp_linux_dmabuf_v1` in `wayd` + EGL platform + Firefox prefs) and it is the only route that can be built and gated in CI today. Route 2 follows on the HP after S1d (RCS engine); only the vendor uAPI shim and the engine driver are new. Route 3 is not on any shortest path: zink needs a *hardware* Vulkan below it (anv on Intel needs the same i915 uAPI as iris, or Venus in a newer QEMU) and our software ICD would only reproduce what Firefox's own software WebRender (SWGL) already does.

Honest limit: route 1 proves the chain on the build server with a CPU-based host GL (llvmpipe), so it can prove correctness but not the 16 ms goal. The goal needs a host with a real GPU (dev machine) for route 1, or the HP for route 2.

## 2. What Firefox needs

- Hardware WebRender needs OpenGL 3.2+ or GLES 3.0+ [web: [Fedora wiki](https://fedoraproject.org/wiki/Firefox_Hardware_acceleration)] and, on Wayland, dma-buf: the message "Hardware Webrender requires DMAbuf support" appears when it is missing [web: [Mozilla bug 1730936](https://bugzilla.mozilla.org/show_bug.cgi?id=1730936)]. `about:support` shows whether Compositing is WebRender or WebRender (Software).
- Chain [memory]: WebRender -> EGL (Wayland platform) -> Mesa gallium driver -> libdrm -> render node uAPI of the vendor driver; buffers shared with the compositor as `zwp_linux_dmabuf_v1` objects (GBM allocation, modifier LINEAR is enough for a first step).
- Software fallback is automatic, so every stage can ship behind a switch [memory].

## 3. What the guest already has [measured]

- Alpine 3.24.2 root with **Mesa 26.1.6** built for musl: `libEGL`, `libGLESv2`, `libgbm` + `gbm/dri_gbm.so`, `libgallium-26.1.6.so` (44 MB), `libLLVM.so.22.1` (191 MB), `libdrm` + vendor libdrm libs, `wayland-libs-{client,egl,cursor}` (`/root/fxhp/fx-root`, 147 packages). Alpine's Mesa builds the gallium drivers into one `libgallium`: strings show `iris`, `crocus`, `zink`, `llvmpipe`, `radeonsi`, `nouveau`, `vmwgfx`/svga and the `virtio_gpu` (virgl) path. **No Mesa build is needed for any of the three routes**; a rebuild would only be needed to drop LLVM (llvmpipe links it even for softpipe).
- The X-Remote GUI already runs Mesa EGL on the Wayland platform with llvmpipe, buffers through `wl_shm` [documented: `docs/xremote/linux-gui.md`].
- Our kernel: DRM layer with `/dev/dri/card0` (226,0) and `renderD128` (226,128) [measured: probe `ls`], dumb buffers, KMS, atomic, PRIME, syncobj; **no vendor 3D uAPI** [documented: `docs/DRM.md`]. Kernel-internal virgl is complete enough to composite (`vgpu3d*`, gates `vgpu3dcomp`, `gpucomp` 34/0) [measured].
- `wayd`: `wl_shm` only, no `zwp_linux_dmabuf_v1`, no EGL platform support for GPU buffers [documented: `docs/GPU-PLAN.md`].

## 4. Probe result: Mesa EGL on our Linux ABI [measured]

`tools/mesa/probe.sh` boots QEMU (KVM, `-vga std`, boot words `osum vfs gfx`) with the Alpine root plus the Mesa libs and Alpine's `kmscube` (GBM + EGL + KMS, sha256-pinned apk) and runs it against `/dev/dri/card0` three times.

| Run | Result |
|---|---|
| default loader | libEGL, libgallium (44 MB) and libLLVM (191 MB) load and map under the Linux ABI without a kernel fault; EGL walks the GBM formats (`No DRI config supports native format ...`). Mesa prints **`MESA-LOADER: failed to retrieve device information`** on every probe of the node (14 times in the three runs); `kmscube` then keeps running until the 200 s timeout (rc 143, no crash, no picture check possible without a screen dump) |
| `MESA_LOADER_DRIVER_OVERRIDE=virtio_gpu` (virgl forced) | the winsys reaches our render node and issues **`ioctl(fd, 0xC0186449)` = `DRM_IOCTL_VIRTGPU_GET_CAPS` (nr 0x49)**, answer **ENOTTY** (twice), then `virtio_gpu: driver missing` (twice); Mesa falls back and `kmscube` runs until the timeout (rc 143) |
| `MESA_LOADER_DRIVER_OVERRIDE=kms_swrast` (software over KMS) | `eglInitialize` fails: **`EGL_NOT_INITIALIZED ... DRI2: failed to get compatible render device`**, again preceded by the device-information message; `kmscube` exits with rc 255 |
| syscall trace (`fremdtrace`) | `readlink` returns EINVAL 5 times in the virgl run (the trace does not show the path; consistent with sysfs symlinks [memory]); `open` ENOENT 143 (default run) and 86 (`kms_swrast` run), mostly config files |

Reading: two kernel gaps show up before any rendering. (a) libdrm/Mesa cannot identify the device: `drmGetDevice2` and Mesa's loader read sysfs (`/sys/dev/char/226:N` symlink, `device/{vendor,device,uevent}`, `subsystem`) [memory]; our sysfs does not provide it. It blocks **all three** routes and even software over KMS. Effort S-M, 1-2 pw. (b) The virtio-gpu driver-private ioctl range is empty; the first call Mesa makes is `GET_CAPS`.

## 5. Interfaces per route

### 5.1 Route 1: `virgl` (gallium driver `virgl`, winsys over `virtio_gpu` DRM)

| Needed | State | Effort |
|---|---|---|
| sysfs device info for libdrm/Mesa loader (see section 4) | missing [measured] | S-M |
| `DRM_IOCTL_VERSION` name `virtio_gpu` on the node that offers the uAPI [memory: loader chooses the driver by name] | name is `osum` [documented: `drmcore.fi`] | S |
| virtio-gpu uAPI (11 ioctls, all in `DRM_COMMAND_BASE` range): MAP, EXECBUFFER (flags FENCE_FD_IN/OUT, RING_IDX), GETPARAM (3D_FEATURES, CAPSET_QUERY_FIX, RESOURCE_BLOB, HOST_VISIBLE, CROSS_DEVICE, CONTEXT_INIT, SUPPORTED_CAPSET_IDs, ...), RESOURCE_CREATE, RESOURCE_INFO, TRANSFER_FROM_HOST, TRANSFER_TO_HOST, WAIT, GET_CAPS, RESOURCE_CREATE_BLOB, CONTEXT_INIT [web: [virtgpu_drm.h](https://raw.githubusercontent.com/torvalds/linux/master/include/uapi/drm/virtgpu_drm.h)]. Plain virgl needs the first nine; blob and context-init are for Venus/native contexts [memory] | none implemented; kernel-internal wire protocol exists (`vgpu3d*`) | 4-6 pw (= roadmap r921 S1a) |
| per-fd virtio contexts and resource ids, reaped on close; EXECBUFFER copies the process's virgl stream into SUBMIT_3D. Today one SUBMIT_3D holds 1016 dwords and ATTACH_BACKING at most 250 runs [documented: GPU-PLAN section 5/7]; Mesa streams and textures are far larger | open | M (scatter command buffers, long backing lists) |
| fence fds (`sync_file`) for FENCE_FD_OUT/IN, or only `WAIT` for a first step | syncobj exists in `drmsync*.fi`; sync_file fds [documented: `drmsyncfd.fi`] | S-M |
| dma-buf share between client and compositor: `PRIME_HANDLE_TO_FD` / `PRIME_FD_TO_HANDLE` on real fds, GEM = shm pages [documented: `drmprime.fi`]; cross-process sharing of a virgl resource is guest-internal (the host id is global), the compositor attaches it to its own context (the r938 texture path) | partly | M |
| `wayd` `zwp_linux_dmabuf_v1` (v3 formats/modifiers, later v4 feedback) + `wl_drm`-free EGL Wayland platform path | missing [documented] | M (2-3 pw) |
| compositor imports client resources as textures (`wmdgpu`) | stage S1b done for shm layers; client resources open (r938) | M |
| Firefox prefs/env: `gfx.webrender.all`, `MOZ_ENABLE_WAYLAND`, `MOZ_DRM_DEVICE`/render node, gate `about:support` | open | S |

Effort 12-18 pw in total [judgement]. Risks: (1) CI host has no GPU: correctness gates only (llvmpipe), the frame-time goal needs a GPU host. (2) QEMU 7.2 + virglrenderer 0.10.4 here are old; Venus (Vulkan) needs QEMU 8+ and virglrenderer 1.0+ [memory]. (3) `egl-headless` is unusable without a render node on the server [documented: `docs/RUNDE-GPU3D.md`], so GL gates stay on `gtk,gl=on` under Xvfb. (4) QEMU 7.2.22 answers OK to `SET_SCANOUT` of an unknown resource id (found in r937, host trace): guest bugs there are silent.

### 5.2 Route 2: `iris` (HP HD 620, Gen9.5; Dell HD 4600 = Haswell uses `crocus`)

| Needed | Notes |
|---|---|
| i915-compatible render node: `GETPARAM`/`QUERY` (topology, engines, memory), `GEM_CREATE`, `GEM_MMAP_OFFSET` (WB/WC/UC), `GEM_WAIT/BUSY/SET_DOMAIN`, `GEM_CONTEXT_CREATE_EXT` + `SETPARAM`, `GEM_VM_CREATE`, `GEM_EXECBUFFER2_WR` with softpin, no-reloc, handle LUT and fence in/out, syncobj, `GET_RESET_STATS`, PRIME. iris refuses to start without context isolation (kernel 4.16 feature set) and EXEC_NO_RELOC/HANDLE_LUT [web: [Mesa commit](https://lists.freedesktop.org/archives/mesa-commit/2020-April/102334.html)]; the exact ioctl list is [memory] |
| **our** engine driver below it: RCS execlists, context images, PPGTT (3/4-level), batch submission, hang detection and reset. On the HP a BCS blit completes but no pixel arrives (`blit_status` 6/8) and the machine is unstable [documented: GPU-PLAN section 1, roadmap r27/r433] | this is S1d (8-12 pw) before any uAPI work |
| security of user batches (privileged commands, register access) | cmd parser or HW-privilege split [memory] |
| shared with route 1: sysfs info, dma-buf, sync fds, `wayd` dmabuf, EGL, Firefox prefs | |
| Dell (Haswell): legacy ring submission, different display registers, `crocus` | separate port, 12-20 pw [documented] |

Effort: 10-14 pw uAPI shim + S1d 8-12 pw + shared 8-10 pw = **30+ pw** [judgement; GPU-PLAN S3b says XL]. Risk: very high: every test is a reboot on the Boss's only HP; no CI hardware. `linuxkpi` import of i915 stays rejected (397k lines [documented: GPU-PLAN section 2]).

### 5.3 Route 3: `zink` over our Vulkan ICD

- zink's baseline is Vulkan 1.2 plus a long extension/feature list (profile `VP_ZINK_requirements.json`) [web: [Mesa zink docs](https://docs.mesa3d.org/drivers/zink.html)].
- Our ICD (`lib/vulkan`, 34/0) is a CPU rasterizer on the SWR core with a fUi subset: SPIR-V capability `Shader` only, no compute pipeline, no transform feedback [documented: `docs/GFX-STACK.md`]. Reaching zink's list is XL (20+ pw) and the result still rasterizes on the CPU: no GPU gain over Firefox's own software WebRender.
- Revisit only when a hardware Vulkan exists below (anv = same kernel work as route 2, or Venus on a newer QEMU).

### 5.4 Side route: VirtualBox (the Boss's laptop VM)

`libgallium` contains the `svga` driver for the `vmwgfx` DRM uAPI [measured]. Whether VirtualBox 7.2's VMSVGA offers guest-backed SVGA3D objects is unknown: roadmap r927 (V0 probe) decides. Effort L-XL; not before route 1 works.

## 6. Licenses [memory, verify before shipping]

- Mesa (incl. iris, virgl, zink, llvmpipe): MIT; LLVM: Apache-2.0 with LLVM exception; both ship as separate userland packages from Alpine (already how Firefox ships).
- DRM uAPI headers (`virtgpu_drm.h`, `i915_drm.h`, `drm.h`) carry MIT-style licenses with the Linux syscall note, so re-implementing the ABI numbers is allowed. Linux driver code (GPL-2.0-only) is not imported: our own driver code follows the repo license (GPL-2.0-only until the Boss decides) [documented: `docs/LICENSES.md`].
- Intel firmware (DMC, GuC, HuC from `linux-firmware`): redistributable binary blobs under Intel's license (no modification, license text ships with them). Gen9 render execlists need none; the display DMC is optional for power states. Ship as a separate store package with the license file.

## 7. Reproduce

```
KERNEL=<osum.mb of main> bash tools/mesa/probe.sh <outdir>
```
Needs network (Alpine apk, pinned sha256), `/root/fxhp` (output of `tools/linuxapps/prep-firefox.sh`) and runs through `/root/jarvis/bin/heavy` (about 4 minutes). Output: counts of the Mesa loader messages and the failing ioctl request codes of the guest trace.

## 8. Roadmap mapping

Existing and reused: r921 (S1a virtio-gpu uAPI), r924 (S3a Mesa virgl + EGL), r925 (S3b iris), r926 (S4 Firefox), r927 (V0). New items from this plan: sysfs device info for libdrm (blocks all routes), `zwp_linux_dmabuf_v1` in `wayd`, Mesa runtime store package (`gbm/dri_gbm.so`, libgallium, LLVM; the Firefox spec lacks them), r938 client resources as compositor textures, async fence queue in `vgpu.fi`.

## 9. Status after M0 + M1 (30.11.2026, main 294f625cd) [measured]

- Landed: sysfs device info (`kernel/devmodel/`) and the virtio-gpu uAPI (`kernel/gfx/drm/virtgpu/`), see `docs/DRM.md` section 8. Gate `tools/drm/virtgpu.sh` 54/0: `drmGetDevice2` paths, `DRM_IOCTL_VERSION` = `virtio_gpu`, GETPARAM, GET_CAPS, RESOURCE_CREATE/MAP/TRANSFER, EXECBUFFER with a virgl CLEAR stream and pixel-exact readback (red, then blue), counter-proofs old kernel and device without GL.
- Probe (`tools/mesa/probe.sh`, now virtio-vga-gl under Xvfb): `MESA-LOADER: failed to retrieve device information` is gone, `eglInitialize` succeeds (EGL 1.5, vendor Mesa Project, configs listed), and the only failing syscall ioctl left is `0x5413` (TIOCGWINSZ of kmscube). `DRM_IOCTL_VIRTGPU_GET_CAPS` no longer fails.
- **Correction of section 3:** the Alpine `libgallium-26.1.6.so` in `/root/fxhp/fx-root` does **not contain the virgl driver**. The string `virtio_gpu: driver missing` in it is the stub of a disabled driver (no `VIRGL_DEBUG`, no `virgl (` renderer string; `iris` 17 and `crocus` 19 string hits). Result: `virtio_gpu: driver missing` is still printed (2x per case, also with `/usr/lib/dri/virtio_gpu_dri.so` mapped to libgallium) and kmscube runs until the timeout (rc 143). Route 1 therefore needs a Mesa build with `-Dgallium-drivers=virgl` (musl; LLVM can be dropped with `-Dllvm=disabled` if softpipe is enough) or an Alpine package that ships virgl. This is the next blocker, not the kernel.
- Next: build Mesa with virgl for musl into the Gast root (store package), rerun the probe: expected next kernel gaps are fence fds (`EXECBUFFER` flag refused), scan-out of virgl GEM objects (no host-to-guest transfer before the flip in `kmsgfx`), and the global shm table size.

## 10. Status after the virgl build (30.11.2026) [measured]

26.12.: the package is now `mesa` (virgl plus Intel drivers), current build and install commands: `tools/mesa/README.md`.

- Build: `tools/mesa/build.sh <outdir>` (Alpine 3.24.2 minirootfs + `apk add` build tools in a bwrap root, Mesa 26.1.6 tarball sha256 `5296b88a0f1e012e2cb9ada150a2bbadf728ca81e5a4fb2ab43c83a4d2158606`, sha512 equal to Alpine's APKBUILD) with `-Dgallium-drivers=virgl,softpipe -Dllvm=disabled -Dplatforms=wayland -Dglx=disabled -Dvulkan-drivers=`. About 2 minutes under `heavy` (64 cores, measured 15:32:35 to 15:34). `libgallium-26.1.6.so` is 18.6 MB (Alpine's: 44 MB plus 191 MB LLVM). In 26.1 libEGL, libGLESv2 and `gbm/dri_gbm.so` link `libgallium` directly, so no `dri/*_dri.so` files are needed for EGL and GBM.
- Output (`mesa-virgl-26.1.6/`): `root/` runtime tree (libEGL, libGLESv2, libgbm, `gbm/dri_gbm.so`, libgallium, `drirc.d`, license texts MIT, SGI-B-2.0, BSL-1.0, `license.rst`), `files.tsv` (path, size, sha256), `needed.txt` (NEEDED libraries: libdrm, libexpat, libz, libzstd, libstdc++, libgcc_s, libwayland-client), `apk-installed.txt`, `meson-config.txt`, a deterministic `.tar` with `.sha256`.
- Package: `tools/mesa/mkpkg.py <outdir>/mesa-virgl-26.1.6 --launcher <lxapp> --out <dir> --version 26.1.6` builds the store package `mesa-virgl` (kind=runtime, needs `linuxrt`, payload parts + manifest) with the lxstore builder (`tools/linuxapps/lxstore/mkpkgs.py`). The guest root takes the files from the package, Alpine's `libgallium` is not touched.
- Probe (`KERNEL=<osum.mb> bash tools/mesa/probe.sh <out>`, kmscube on `/dev/dri/card0`, QEMU virtio-vga-gl): `GL_RENDERER` = `virgl (LLVMPIPE (LLVM 15.0.6, 256 bits))` (the host side is llvmpipe), `OpenGL ES 3.2 Mesa 26.1.6`, GLSL ES 3.20, kmscube `Rendered 299 frames in 7.4 s (40 fps)` with 0 errors. The only failing ioctl left is `0x5413` (TIOCGWINSZ of kmscube).
- Kernel gaps closed: EXECBUFFER `FENCE_FD_OUT` (a signaled sync_file fd, every submit is synchronous), `RING_IDX` accepted, unknown flags refused; scan-out of a virgl object (`vgscan.pull`: TRANSFER_FROM_HOST of the framebuffer box before the copy to the screen, in `kmscrtc.show`).
- Not needed by kmscube, still open: RESOURCE_CREATE_BLOB, CONTEXT_INIT parameters (GETPARAM reports CONTEXT_INIT 0, Mesa then skips the call), PRIME sharing of virgl objects with `wayd` (M2), USHM limit with many objects, one shared virtio command buffer without its own lock (DRM under L_FS, `wmdgpu` under L_GUI; `wmdgpu` is off by default, so the two do not meet today).


## 11. r961 stripes, r962 package feed, r963 command ring lock (30.11.2026) [measured]

- **r961 root cause: not a kernel or Mesa format/stride bug.** The cube faces showed vertical R/G/B columns in the Xvfb screenshot of the `gtk,gl=on` window. Evidence chain (temporary serial logging, removed again): (1) `RESOURCE_CREATE` of the scan-out BO: target 2, format 2 (B8G8R8X8), bind 0x14000A (SHARED|SCANOUT|SAMPLER_VIEW|RENDER_TARGET), 800x600, size 1996800, stride 3200; `ADDFB2`: XRGB8888 (`XR24`), pitch 3200, offset 0; flip box 800x600, pitch 3200, TRANSFER_FROM_HOST stride 3200: all consistent. (2) Guest memory right after the pull and the framebuffer right after `copy_rows` are byte-identical and a smooth XRGB gradient (`0xff381675 0xff391575 0xff3a1575 ...`). (3) The same columns appear for the plain `t_drm` solid-colour quadrants (dumb buffer, no Mesa, no virgl) in the same window: a solid red area shows the repeating triple red, green, blue, which is what a 4-byte pixel stream looks like when it is read as 3-byte pixels. (4) The picture is byte-identical when the 2D scan-out resource is created as B8G8R8A8 instead of B8G8R8X8, and with another Xvfb size or pixel depth list. The window is also squeezed (480x480 or 600x600 for an 800x600 scan-out). The distortion therefore sits in the host display chain of this harness (QEMU 7.2.22 gtk-gl, virglrenderer 0.10.4, llvmpipe under Xvfb), not in the guest. Consequence: Xvfb screenshots cannot judge colours or pixel exactness here; they only show "something changes".
- **Gate (`tools/drm/virtgpu.sh` 70/0):** `vg_pattern_{tight,padded}_{resource,upload,setcrtc,pixels_exact}` in `t_virtgpu.c`: a 96x40 B8G8R8X8 virgl BO gets a per-pixel pattern, `TRANSFER_TO_HOST` with stride = pitch (384 tight, 640 padded), the guest backing is clobbered with 0xA5, `ADDFB2` + `SETCRTC` pull the host pixels back, the backing is compared pixel-exact (colour bits). Counter-proof: `KERNEL_PREV` (kernel without the scan-out pull, e12ee0aee) fails both `pixels_exact` rows.
- **Probe:** `tools/mesa/probe.sh` runs Xvfb 1280x1024 by default (`MESA_PROBE_SCREEN`), QEMU display options via `MESA_PROBE_DEVICE`.
- **r962 package:** `tools/mesa/mkpkg.py` with a real `lxapp` launcher (`tools/sync/build.sh <out> 0 lxapp`) builds `mesa-virgl-26.opk` + 3 payload parts (170 KB + 19.4 MB). `tools/linuxapps/lxstore/stage_feed.sh <pkgs>` (dry run, output in a temp dir, live feed untouched) signs and publishes it into a copy of the live feed (version 11, 20 packages); `tools/storecat/run.sh` is 10/0 after `mesa-virgl` is registered as a runtime package (`LINUX_RUNTIMES`, not shown in the app grid). **Not done:** `stage_feed.sh --live` (live store feed) and the guest install from the store.
- **r963 lock:** new reentrant interrupt-safe spin lock `L_VGPU` (`kernel/sync/vgpulock.fi`) around whole command sequences of the one shared virtio ring: `vgioctl.run`, `vgscan.pull`, `vgstate.sweep/client_gone`, `vgpu.present` (2D present) and `sysgpu.open/frame/read` (wmdgpu). Gates on the new kernel: virtgpu 70/0, drm run 28/0, ext 68/0 (also 4 cores), atom 73/0, vgpu3d 17/0, gpucomp 34/0. **Not covered:** modeset/resize paths inside `vgpu.fi` (boot time and window manager), a stress test with the desktop (`wmdgpu`), a DRM client and the 2D present on several cores at once.
- **M2 (wayd `zwp_linux_dmabuf_v1`, PRIME of virgl resources, EGL client, Firefox WebRender):** not started; `wayd.fi` is a 2766-line file that needs splitting first (roadmap).
