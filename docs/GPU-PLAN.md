# GPU plan v3: real acceleration on every GPU class (10.12.2026)

Replaces v2 (30.11.2026). Older material stays where it is and is only linked: option analysis
`docs/GPU-OPTIONS-2026-10.md`, Mesa route study `docs/MESA-PLAN.md`, Intel register facts
`docs/INTEL-GPU.md`, DRM uAPI details `docs/DRM.md`, linuxkpi symbol survey `docs/LINUXKPI-PLAN.md`,
store format `docs/DRIVER-STORE.md`. Where those files contradict this plan, **this plan wins**
(notably `docs/gpu/MESA-INTEL.md` option A, see section 6.1).

Picture: `docs/img/gpu-stack.png` (layers x vendors, green = works and gated, orange = partly / QEMU only,
red = missing).

Tags: **[measured]** = counted or run in this round (commands in section 13). **[repo]** = existing gate, doc
or roadmap item on main a3e4dd404. **[web]** = source linked in section 14. **[judgement]** = estimate.
Effort in person-weeks (pw), always a judgement.

## 0. Core decision

1. **One kernel GPU core, generic objects:** `kernel/gfx/drm` owns buffers, address spaces, queues,
   submit, fences/syncobj, dma-buf and KMS for every GPU; vendor code only fills command buffers and
   loads firmware (section 3).
2. **Real GPUs from Intel, AMD and NVIDIA come through linuxkpi** (FreeBSD drm-kmod model): unmodified
   i915/xe, amdgpu and nouveau as signed store packages that plug into that core; we write no own
   engine driver for foreign silicon. Native code stays for what the image needs (GOP, simple display,
   native Intel display as safe fallback) and for paravirtual devices (virtio-gpu).
3. **Vulkan is the one graphics API upwards.** Apps, fUi and the compositor use Vulkan through the
   Khronos loader; GL (Firefox WebRender, old apps) runs over Zink; the CPU path (fUi painter / own SWR
   ICD / lavapipe) is always the fallback.
4. **The compositor becomes a normal DRM + Vulkan client** (wmd/wayd with linux-dmabuf and explicit
   sync); the kernel-internal virgl compositor (`vgpu3dwm*`, `CP_GPU_*`) is a Sonderweg and is retired.
5. **Order by the Boss's devices:** QEMU first (CI), then Intel (HP Gen9.5, Surface Gen12, Dell
   Gen7.5), then NVIDIA (FLEI-ONE RTX 3060), VMs (VirtualBox), AMD and ARM only once there is a test
   device; an own GPU later plugs into the same core without linuxkpi (section 9).

## 1. Inventory on main a3e4dd404

| Layer | State | Evidence |
|---|---|---|
| DRM core `kernel/gfx/drm` | 44 files, 4882 lines **[measured]**: card0/renderD128, dumb buffers, KMS legacy + atomic, planes, properties, PRIME, syncobj binary+timeline, sync_file, eventfd, virtual vblank | gates drm 25/0, ext 68, atom 74, libdrm (modetest) **[repo]** |
| virtio-gpu uAPI (`drm/virtgpu/`) | 11 ioctls (GETPARAM, GET_CAPS, RESOURCE_CREATE, MAP, TRANSFER, EXECBUFFER + fence fd, WAIT ...) on the native virgl path | gates virtgpu, vgstress **[repo]** |
| Mesa | Mesa 26.1.6 virgl built for musl, signed store runtime `mesa-virgl`; dEQP GLES2/3 ratchet (29 groups vs a Linux guest) | `tools/mesa/*`, gate deqp **[repo]** |
| Firefox | hardware WebRender over wayd `zwp_linux_dmabuf_v1` v4 on virgl in QEMU; not faster than software on the llvmpipe CI host (r992) | gate fxgpu, r986 done **[repo]** |
| Compositor | wmd (Ring 3) composes on CPU; opt-in kernel-internal virgl compositor (`wmdgpu`, damage upload, scan-out present) | gates gpucomp 34/0, gpucompdesk **[repo]** |
| Intel native | `lib/gpu/intel` 4947 + `kernel/drv/gpu/intel` 3014 lines **[measured]**: Gen9 modeset/EDID/flip/GGTT on the HP, Gen11/12 flip (host only), BCS + RCS engines only in models; no pixel from an engine on silicon (r433) | gate intelgpu, docs/INTEL-GPU.md section 13 **[repo]** |
| linuxkpi | shim 153 files, 9916 lines **[measured]**: bochs DRM (S0), iwlwifi Gen2/Qu and rtw89 build to 0 undefined; **no** dma-fence, dma-resv, dma-buf, sync_file, drm_sched, drm_syncobj, i2c, pwm, backlight, pm_runtime, iommu, xarray/idr, ww_mutex (0 files mention them) **[measured]** | gates linuxkpi, lkpi80211, lkpiax201 **[repo]** |
| Store | signed packages, PCI/USB/ACPI auto-bind (`kernel/bus/drvstore.fi` 1169 lines), tiers native/compat, owner switch `drvreg.compat_owns`, firmware served by `fw.request` | gates drvstore, drvfeed 51/0, tiers **[repo]** |
| Vulkan | own CPU ICD `lib/vulkan` 2893 + SWR 1589 + SPIR-V 3682 lines (fragment stage only) **[measured]** | gates vkguest, spirv **[repo]** |
| VMs | virtio-gpu 2D/3D, VMSVGA 2D only, Bochs/GOP; Hyper-V synthetic video: none | **[repo]** |
| Other | aarch64: QEMU `virt` bring-up only (7 files, 788 lines) **[measured]**; no AMD/NVIDIA/ARM GPU code | |

**Device fact corrected:** FLEI-ONE is Ryzen 7 3800X + B450 + **RTX 3060 (GA106)** (memory entries 03.09.
and later); the 3800X has no iGPU. So *no* device of the Boss has an AMD GPU today; "Boss PC NVIDIA" and
"FLEI-ONE" are the same machine.

## 2. Layer picture

```
 App (Firefox, fUi apps, games)      compositor wmd/wayd       Vulkan is the API; GL = Zink on Vulkan
 ───────────────────────────────────────────────────────────────────────────────────────────────────
 Khronos Vulkan loader + ICD json    EGL/GBM (Mesa)            fallback ICDs: lavapipe, own SWR ICD
 Mesa driver: anv/hasvk, radv, NVK, panvk, turnip, v3dv, venus, own backend   (+ zink for GL)
 libdrm (unchanged)
 ─────────────── uAPI: /dev/dri/card0 + renderD128, Linux ioctl numbers ─────────────────────────────
 kernel/gfx/drm GENERIC CORE: device query, BO, VM, queue, submit, syncobj/sync_file, dma-buf, KMS
   └ compat families: native (virtgpu, own GPU) translate; Linux drivers bring their own (linuxkpi)
 vendor driver: native Firn (virtio-gpu, simple display, own GPU) | linuxkpi package (i915/xe,
               amdgpu, nouveau, vmwgfx, panthor, v3d, msm)
 firmware (signed store blobs): Intel DMC/GuC/HuC, AMD PSP/SMU/MES/DMCUB, NVIDIA GSP
 hardware ─► display engine (KMS: CRTC, planes, connectors) ─► panel / monitor
```

Rules: (1) one path per layer, no vendor branch above the driver row; (2) everything that is not
needed to boot and reach the store is a store package (driver, firmware, Mesa); (3) the CPU path stays
default until a stage gate is green on that device, then flips per PCI id (`nativepolicy`-style list).

## 3. Generic kernel interface (one core, vendor-neutral)

Goal: the kernel interface looks the same for every GPU. Vendor-specific is only the **content** of
command buffers (the ISA and packets the Mesa driver writes) and the **firmware**.

### 3.1 Generic objects in `kernel/gfx/drm`

| Object | Operations | Today |
|---|---|---|
| Device | query: vendor/device id, memory regions (system, VRAM, host-visible), engines/queue classes, VA range, timestamp frequency, caps | sysfs device info + GETPARAM for virtgpu only |
| Buffer object (BO) | create (size, placement, cache mode), mmap offset, close, PRIME export/import (dma-buf fd), wait/busy | dumb BOs on shm pages; PRIME |
| Address space (VM) | create/destroy, VM_BIND/UNBIND of BO ranges at GPU addresses, async with syncobj in/out | missing |
| Queue (context) | create (engine class, priority), destroy, reset state (guilty/innocent) | missing (virtio ctx per fd only) |
| Submit | EXEC(queue, command buffer addresses, wait syncobjs, signal syncobjs) | virtgpu EXECBUFFER only |
| Fence / syncobj | dma-fence inside the kernel; syncobj binary + timeline, sync_file, eventfd to userspace | syncobj, sync_file, eventfd (CPU-signalled) |
| Scheduler | per-queue job queue, dependency resolution, timeout -> driver reset hook (drm_sched-like) | missing |
| KMS | CRTC, planes, connectors, atomic, vblank/flip events, master arbitration | done for native backends |

The VM_BIND + EXEC shape is what the newest Linux drivers converged on (xe, nouveau's new uAPI,
panthor, asahi, nova plans) and what Fuchsia Magma uses (buffers, contexts, command buffers, semaphores)
**[web]**. Our own GPU (section 9) and every future native driver use exactly this interface; it is
exposed as an Osum driver-private ioctl family in the `DRM_COMMAND_BASE` range so libdrm stays unchanged.

### 3.2 Compat families: who implements which ioctl

| uAPI part | Generic core | virtio-gpu (native) | Intel i915/xe (linuxkpi) | AMD amdgpu (linuxkpi) | NVIDIA nouveau (linuxkpi) | Own GPU (native) |
|---|---|---|---|---|---|---|
| fd, minors, VERSION, GET_CAP, master | core | core | core | core | core | core |
| GEM handle table, GEM_CLOSE, PRIME, dma-buf fds | core | core | core (shim bridges `drm_gem_object` to core handles) | core (bridge) | core (bridge) | core |
| syncobj, sync_file, eventfd | core | core | core (shim maps `drm_syncobj_*` to core) | core | core | core |
| KMS / atomic / vblank events | core | core + virtio backend | core + i915 display, its buffer adopted as panel | core + DC bridge | core + nouveau disp bridge | core + own backend |
| BO create with placement | generic op | RESOURCE_CREATE(_BLOB) translates | `I915_GEM_CREATE_EXT` / `XE_GEM_CREATE` in Linux code | `AMDGPU_GEM_CREATE` in Linux code | `NOUVEAU_GEM_NEW` in Linux code | generic ioctl directly |
| VM bind | generic op | n/a (host owns VA) | softpin in execbuf2 / `XE_VM_BIND` | `AMDGPU_GEM_VA` | `NOUVEAU_VM_BIND` | generic ioctl directly |
| Submit | generic op | EXECBUFFER translates (virgl/venus stream) | `EXECBUFFER2` / `XE_EXEC` | `AMDGPU_CS` | `NOUVEAU_EXEC` | generic ioctl directly |
| Command buffer content | opaque | virgl/venus protocol | Intel MI/3D packets + EU ISA | PM4 + GCN/RDNA ISA | NV class methods + SASS | own ISA |
| Firmware | `fw.request` | none | DMC, GuC/HuC (Gen12+), GSC | PSP, SMU, MES, DMCUB, VCN | GSP-RM (Turing+) | own, open ABI |

Honest limit: for linuxkpi drivers the vendor ioctls run **inside the Linux driver**, because Mesa's
anv/radv/NVK speak exactly those. The core still owns everything a second process or the compositor can
see (handles, dma-buf, fences, KMS), so wmd, wayd, Firefox and Task Manager see one model.

**Changed 22.12.2026 (M2):** the Linux DRM core (`drm_drv.c drm_file.c drm_ioctl.c drm_auth.c drm_lease.c drm_gem.c drm_prime.c
drm_syncobj.c drm_vblank.c drm_mode_config.c drm_mode_object.c` plus `drm_client*.c drm_sysfs.c drm_pci.c`) **is compiled unmodified**
into the base module `linuxkpi`, as `docs/LINUXKPI-PLAN.md` section 7 first planned. This section used to say the shim re-implements
those 11 files. The measurement against it: 7 of the 11 compiled at once, the rest needed small shim headers, while the re-implementation
had a `drm_device` layout of its own for bochs and dummies behind real names (`drm_ioctl` always -ENOTTY, `drm_is_current_master` always
true), so i915 would have linked and then failed. What stays with the kernel's core: the storage of buffers (a GEM object can be backed by a
generic-core buffer, `shim/drmrt/gem.c`), the display (`shim/drmrt/kms_client.c`, an in-kernel DRM client whose buffer becomes the kernel's panel) and the
file descriptors of user processes. Open: a driver's PRIME/syncobj descriptors live inside the module; handing them to another process
goes through the core and is part of M6/M8. Gate `lkpidrmlink` turns red when the shim defines a DRM structure or function of its own again.

## 4. How others do it (research)

| System | Route | Lesson for us |
|---|---|---|
| FreeBSD drm-kmod | Linux DRM drivers (i915, amdgpu, radeon) recompiled over linuxkpi in base; ported to Linux 6.12 LTS for 15.1, 6.13/6.14 in review; Xe not ported, RDNA4 missing, stability work on i915/amdgpu ongoing **[web]** | the route works for Intel+AMD on a non-Linux kernel, 1-2 LTS behind; new linuxkpi functions belong in the base, not in the driver package |
| Haiku | NVIDIA open kernel module ported, NVK on top, Turing+ only, Vulkan only, alpha; RadeonGfx = own port of radv with own kernel bits; GL via Zink **[web]** | small team reaches NVIDIA Vulkan via a ported open driver + NVK; GL through Zink is the practical route |
| Fuchsia Magma | own system driver (MSD) per GPU family + Vulkan client driver; msd-intel-gen (Gen9+), msd-arm-mali; Vulkan-centred, UMA-first **[web]** | the generic object model (buffers, contexts, command buffers, semaphores) is enough for a full Vulkan driver; vendor code = MSD + command content |
| Redox | user-space GPU daemons, virtio-gpu 2D, first Intel modeset driver; Mesa backend still to do **[web]** | own drivers for foreign silicon stay at display level for years |
| Asahi | own Rust kernel driver (uAPI merged in 6.15) + Mesa asahi GL / Honeykrisp Vulkan upstream since Mesa 25.1; M3/M4 no GPU yet **[web]** | a new GPU needs kernel driver + Mesa backend + years of reverse engineering; Rust drivers cannot be hosted by a C linuxkpi |
| nouveau / nova / NVK | NVK conformant Vulkan 1.4 Maxwell+, GSP firmware gives reclocking on Turing/Ampere/Ada; Vulkan Video H.264 in Mesa 26.3 (Turing+); nova (Rust, GSP-only successor) still "not ready for end users" in Linux 7.x **[web]** | GA106 today = nouveau + GSP + NVK; nova later and only if Rust can be hosted |

## 5. linuxkpi: what is missing for DRM drivers

| API | Needed by | Shim today | Plan | Effort |
|---|---|---|---|---|
| dma-fence, fence array/chain, dma-resv, sync_file | all | none | clean-room shim, fences backed by the core's fence objects (Linux `drivers/dma-buf` is GPL: reimplement, 4751 lines of reference **[measured]**) | 4-6 pw |
| dma-buf export/import | all | none | bridge to core PRIME / shm objects; VRAM BOs need dma-buf with device attach | 2-3 pw |
| GEM object API | all | `drm_gem` in 4 files (bochs VRAM) | bridge to core handle table (section 3.2) | 3-4 pw |
| TTM | amdgpu, nouveau, vmwgfx, xe | stub mentions | compile Linux `ttm` (9699 lines, GPL-2.0 OR/AND MIT **[measured]**) over shim mm (pages, WC/UC mapping, shrinker stub) | 2-3 pw |
| drm_sched, drm_gpuvm, drm_exec, drm_buddy, drm_mm, drm_suballoc | amdgpu, nouveau, xe, panthor, v3d | none | compile unmodified (scheduler 2443, mem libs 5929 lines **[measured]**); needs real kthreads + workqueues | 2-3 pw |
| KMS helpers (atomic helper, EDID, probe, fourcc, damage, bridge/panel) + `display/` (DP, HDMI, DSC, HDCP helpers) | all display code | subset for bochs | compile unmodified (33925 + 18122 lines **[measured]**); results land in core via `KmsOps` | 3-4 pw |
| xarray, idr, ida, ww_mutex, rbtree, interval tree, rcu/srcu | all | none | clean-room (Linux lib is GPL) | 3-5 pw |
| workqueue, kthread, hrtimer, completion, wait queue (real, not polled) | all | polled stubs (iwlwifi) | map to `sched` threads and timer wheel | 2-3 pw |
| i2c core + algo-bit, DDC | i915, amdgpu, nouveau (HDMI/VGA ports) | none | shim i2c adapter registry (algo-bit 688 lines reference) | 1 pw |
| pwm, backlight class | i915 (eDP), amdgpu (eDP) | none | shim class -> our backlight service (`/proc` + Settings) | 1 pw |
| hdmi infoframes, audio component (HDA codec link) | i915, amdgpu | none | compile `drivers/video/hdmi.c` (1949 lines); component bridge to `kernel/drv/snd/hda` later | 1-2 pw |
| request_firmware(_nowait) | all | 2 files (iwlwifi) | exists via `fw.request`; GPU packages pin blobs like `btfw.tsv` | S |
| runtime PM, PM QoS, suspend/resume hooks | all | none | stubs first (always on), then S3 hooks (`tools/s3`) | 1-2 pw |
| IOMMU / dma-mapping (`dma_map_sg`, coherent, swiotlb) | all | none | identity mapping first (no IOMMU), VT-d/AMD-Vi later | 1-2 pw |
| ACPI (OpRegion/VBT, `_DSM`, video, ATIF/ATCS) | i915, amdgpu, nouveau | none | read-only exports from our ACPI tables | 2 pw |
| mmu_notifier, userptr, shmem files | i915 userptr, amdgpu userptr | none | refuse userptr first (Mesa can live without), shmem over `unixsock` shm | 1-2 pw |
| module loader | all | `MAX_FILE` 512 KiB, `MAX_MOD` 16 **[repo]** | 30 MB files, module-to-module links (drm helpers + driver), compressed packages | 2 pw |
| Rust | nova, asahi, tyr | impossible | out of scope: Rust drivers are not portable through a C shim | - |

Shared base for all four big drivers: ~550 closed API names, per-driver tails 250-400 names
(`docs/LINUXKPI-PLAN.md` section 3: i915 918, amdgpu 841, xe 788, nouveau 641 closed names) **[repo]**.
Base total (rows above): **30-45 pw** **[judgement]**, paid once.

## 6. Decision matrix per vendor

Options: **(a)** own native driver, **(b)** Linux DRM driver over linuxkpi, **(c)** mix.
Linux line counts are C + headers in 6.12.101 **[measured]**; Mesa counts are Mesa 26.1.6 `src/` **[measured]**.

| Vendor / devices | Linux driver size | (a) native effort | (b) linuxkpi effort (after base) | Decision | Mesa (Vulkan / GL) | Risk |
|---|---|---|---|---|---|---|
| **Intel** Gen7.5 (Dell HD 4600), Gen9.5 (HP HD 620), Gen12 (Surface 9a49), Xe/Arc | i915 396935 (display 175729, gt 93867); xe 87570 | Gen9 alone 30+ pw (MESA-INTEL), +Gen12 20-30, +Gen7.5 12-20, +Xe2 GuC 30+: **90-120 pw** | i915 tail **12-18 pw** (covers Gen7.5-Gen12, TGL via i915; xe needs force_probe on TGL **[web]**), xe tail 6-10 pw (Arc/Xe2+, no device) | **(c)**: native display stays as image/safe driver; engines + 3D only via i915 package; native engine work (r1120-r1123, r28/r119/r608/r808) stops | anv (Gen9+, 96244) / hasvk (Gen7-8, 41509); GL: zink, iris/crocus only as gated exception | medium: shim size, HP stability |
| **AMD** GCN/RDNA, iGPU + dGPU | amdgpu 344644 + display 527000 + pm 177487 (+ 4.7 M lines generated register headers) | not feasible (>200 pw, PSP/SMU/MES handshakes) | tail **15-25 pw** | **(b)**, after a test device exists | radv (112605) / GL zink or radeonsi | medium-high: no device, firmware count 646 names |
| **NVIDIA** GA106 (FLEI-ONE), Turing+ | nouveau 214372 | not feasible (>100 pw, GSP RPC + display) | tail **12-20 pw** incl. GSP-RM firmware | **(b)** nouveau + GSP now; nova only when it has a DRM uAPI and Rust hosting exists | NVK (32833) / GL zink | high: GSP firmware size and boot, no proprietary driver possible |
| **virtio-gpu** (QEMU, crosvm) | 5757 | done (virgl), Venus = blob + context init: 3-5 pw | possible but GPL | **(a)** keep native | venus / GL virgl until venus is green, then zink | low |
| **VMware / VirtualBox VMSVGA** | vmwgfx 46877 (GPL-2.0 OR MIT) | SVGA3D + vmwgfx uAPI by hand: 15-25 pw | tail **6-10 pw** | **(b)** vmwgfx package; native 2D stays in the image | GL svga (70365), no Vulkan (zink impossible) | medium: VBox 3D level of the host unverified (r927) |
| **Hyper-V** | hyperv_drm 1163 | simple display 1-2 pw | - | **(a)** display only, CPU rendering | lavapipe / SWR | low (no 3D path for non-Windows guests) |
| **ARM** Mali (panfrost 6274 / panthor 13363), Adreno (msm 103532), VideoCore (v3d 6210 + vc4 25237), Apple (Rust) | see left | - | 4-15 pw each | **(b)** after an arm64 port; Apple not possible (Rust) | panvk / turnip / v3dv; GL zink | n/a until arm64 runs on hardware |
| **Own GPU** | - | native by definition (section 9) | not applicable | **(a)** on the generic core | own Mesa backend (recommended) | see section 9 |

### 6.1 Why (c) for Intel, against `docs/gpu/MESA-INTEL.md` option A
1. Four generations on the Boss's machines need four engine backends natively (ring buffer Gen7.5,
   execlists Gen9/Gen12, GuC on Xe2+); i915 already contains all of them plus the workaround tables.
2. The linuxkpi base (section 5) must be paid for AMD and NVIDIA anyway; Intel then costs only its tail.
3. Native engine bring-up has not produced one engine pixel on the HP since 29.11. (r433); the
   display path, which works, stays.
4. Boss decision 15.11.2026: linuxkpi is the main way for real GPUs; MESA-INTEL deviated without a new
   decision. Confirmation is requested as a need (section 12).

## 7. Userspace: Mesa, loader, compositor

- **Vulkan loader:** Khronos `libvulkan.so.1` (musl build) with ICD json files; our SWR ICD becomes one
  ICD (`osum_swr_icd.json`, lowest priority) instead of being `libvulkan.so.1` itself. Firn's fUi loads
  `libvulkan.so.1` already (`dynlib.open`) **[repo: GPU-OPTIONS section 1]**.
- **GL:** Zink (53259 lines) over the hardware Vulkan driver; EGL + GBM from Mesa; Firefox WebRender
  needs GL 3.2+/GLES 3.0 + dma-buf on Wayland **[repo: MESA-PLAN section 2]**. Exceptions (native GL
  driver) only where a gate shows Zink is not usable: Haswell (hasvk is incomplete), VMs without Venus
  (virgl), VMSVGA (svga). Boss decision requested.
- **Packaging:** one Mesa build, split into store packages per driver (`mesa-common` = loader, EGL, GBM,
  zink, NIR runtime; `mesa-intel`, `mesa-nvk`, `mesa-radv`, `mesa-venus`, ...), auto-installed together
  with the kernel package by PCI id. Today: one musl package `mesa` (virgl, softpipe, iris, zink, anv): libgallium
  holds all gallium drivers, so a split by driver would mean conflicting files.
- **wayd:** `zwp_linux_dmabuf_v1` v4 done; next `wp_linux_drm_syncobj_v1` (explicit sync, needs core
  timeline syncobj: present) and `wp_presentation`. Format modifiers from the driver (tiled/compressed)
  instead of LINEAR-only.
- **Compositor:** wmd composes through fUi's Vulkan backend (Firn `lib/fui/gpu_vk.fi`) on the render node,
  client buffers imported as dma-buf, scan-out through KMS atomic (direct scan-out of fullscreen
  clients later). fUi blur/shadow/glass become shaders in fUi (one implementation for apps and
  compositor). CPU painter stays as fallback per device. Retire `vgpu3dwm*` + `CP_GPU_*` after the gate.
- **Video:** VA-API in Mesa covers radeonsi/nouveau/virgl; Intel needs `intel-media-driver` (not Mesa) or
  Vulkan Video in anv; NVK has H.264 decode in Mesa 26.3 (Turing+) **[web]**. Plan: Vulkan Video first
  (one API), VA-API only for Firefox if Vulkan Video is not used by it. Short stage G8.
- **Multi-monitor / HDR:** KMS core already has multi-CRTC objects; Intel/AMD/NVIDIA drivers bring
  multi-head and HDR metadata through atomic properties; wmd needs per-output scale + colour space.
  Out of scope until G4 is green.

## 8. Stage plan with gates

Every stage: CPU path stays default; a boot word / per-PCI-id switch turns the GPU path on; each gate
has a counter-proof (old kernel or mutant red).

| Stage | Content | Gate + metric (counter-proof) | Effort |
|---|---|---|---|
| **G0** done | DRM core, virtio-gpu uAPI, Mesa virgl, Firefox HW WebRender in QEMU, kernel-internal virgl compositor | drm, ext, atom, libdrm, virtgpu, deqp ratchet, fxgpu (software counter-proof), gpucomp 34/0 **[repo]** | done |
| **G1** generic core | BO placement, VM, queue, submit, scheduler, fence objects in `kernel/gfx/drm`; virtgpu reimplemented as a compat family over it; reference backend `refgpu` (CPU-executed command stream, also the own-GPU simulator) | new `tools/drm/gpucore.sh` (musl C): bind/exec/fence/reset on refgpu, 0 leaked objects after close; virtgpu + deqp + fxgpu unchanged; counter-proofs: unbound VA faults, signalled fence before exec refused | 5-7 pw |
| **G2** Vulkan in VMs + compositor on GPU | QEMU >= 9.2 + virglrenderer 1.x with Venus **[memory]** on the CI host (lavapipe host); virtgpu blob resources + CONTEXT_INIT (r958/r964); Khronos loader; wmd on fUi Vulkan; blur/shadow shaders; explicit sync in wayd | `vulkaninfo` shows Venus; desktop shot == CPU path (<= 2/channel); wmd guest CPU per frame <= 1/10 of CPU path while dragging; Firefox over zink-on-venus passes fxgpu; counter-proof `nogpucomp` | 10-14 pw |
| **G3** linuxkpi DRM base | section 5 rows; proof vehicle = unmodified Linux virtio-gpu driver as **test-only** package (GPL, never shipped): same Mesa, same dEQP ratchet as the native family | dEQP totals lkpi == native (+-0), fxgpu green on lkpi, nm closure 0 undefined, counter-proofs: patched hash refused, missing symbol refused, native/lkpi owner switch | 30-45 pw |
| **G4a** Intel HP (Gen9.5) | `lkpi-i915` + firmware (KBL DMC) store package, auto-bind 8086:5916, native display stands down (owner switch), Mesa anv + zink | QEMU: fake-id bind gate; HP via bridge: `vulkaninfo` anv, vkcube 60 fps at 1920x1080, dEQP-VK smoke subset, Firefox WebRender HW, `fxscroll` median <= 16 ms (today 36 ms), 1 h no hang; safe-mode GPU crumb proven | 12-18 pw |
| **G4b** Intel Surface (Gen12 9a49) | same package, TGL DMC + GuC/HuC blobs; i915 (not xe) | same gate set on the Surface; scale-3 desktop frame time | 3-5 pw |
| **G4c** Intel Dell (Gen7.5) | same package (HSW), hasvk + crocus decision by gate | vkcube or es2gears on the Dell | 4-6 pw |
| **G5** NVIDIA FLEI-ONE (GA106) | `lkpi-nouveau` + GSP-RM blobs, KMS on 3440x1440, NVK + zink | FLEI-ONE: modeset native res, `vulkaninfo` NVK, vkcube, Firefox WebRender HW; counter-proof without GSP blob = display only | 12-20 pw |
| **G6** VirtualBox / VMware | read-only VMSVGA 3D probe (r927), `lkpi-vmwgfx` + Mesa svga (GL only) | Boss VM: es2gears on svga; Hyper-V: simple display gate | 7-12 pw |
| **G7** AMD | `lkpi-amdgpu` + firmware per ASIC, radv + zink | needs a device (section 12) | 15-25 pw |
| **G8** video + Firefox polish | Vulkan Video decode (anv/NVK/radv), Firefox VA-API decision, multi-monitor via atomic | 1080p H.264 at < 20 % CPU on the HP; two outputs on FLEI-ONE | 6-10 pw |
| **G9** ARM | panthor/panfrost, v3d/vc4, msm after an arm64 hardware port | per board | 15-25 pw (not counted) |
| **G10** own GPU | section 9 | section 9 | section 9 |

Order: G1 -> G2 (QEMU, CI) and G3 (CI) in parallel -> G4a (HP) -> G4b (Surface) -> G5 (FLEI-ONE) ->
G6 -> G4c (Dell) -> G7 (when a device exists) -> G8. Reason: HP and Surface are daily devices; FLEI-ONE is
the Boss's PC and VM host; the Dell is the oldest; no AMD device exists.

**Effort total** for the Boss's devices (G1-G6, G4c, G8): **89-137 pw** **[judgement]**; with AMD (G7) and
xe/Arc 110-172 pw; ARM and the own GPU come on top.

### G3 progress (11.12.2026, partial)

**[measured]** with `bash tools/lkpidrm/ladder.sh` (gate `lkpidrm`, minutes, tree row `drmtree` of `compat/linuxkpi/sources.tsv`):

| Ladder | Units pinned | Units compile | Headers missing | Undefined (compiling units) |
|---|---|---|---|---|
| `drmcore` (helper layer, section 5) | 100 | 100 (was 80, 11) | 0 | 403 |
| `i915` (all chip generations, display, GT, GuC/HuC, PXP, GVT-g) | 305 | 305 (was 3, 0) | 0 | 1239 |
| `amdgpu` (all ASICs, display, power, KFD, ACP) | 869 | 869 (was 60, 3) | 0 | 953 |

**Part 3 (11.12.2026):** all three lists now compile 100 % unmodified (the numbers above). What moved the count: shim headers in the
6.12 layout for every missing header, the one header outside the DRM tree that `i915/gt/intel_rps.c` includes
(`drivers/platform/x86/intel_ips.h`, now part of the `drmtree` pin), and the DRM runtime `compat/linuxkpi/shim/drmrt`
(ww_mutex with the wait-die rules, a queued call_rcu, kv*, bitmap search, irq_work) that is counted as provided for the ladders.
`undefined` is what remains for the link: mostly time and wait functions, the workqueue, seq_file/debugfs, `dev_name` and
the DRM log functions. The GEM API of the kernel core is now offered under the Linux names (r1601, `shim/drmrt/gem.c`:
`drm_gem_object_init/release/free`, `drm_gem_private_object_init`, handles, lookup, mmap offset, `drm_gem_dumb_map_offset`),
tested on the host in gate `drmlib` against the real `drm_gem.h`/`drm_file.h`, the unmodified `lib/idr.c`, `lib/radix-tree.c`
and `drm_vma_manager.c`; still open there: `drm_gem_prime_*`, flink, and the QEMU gate driving it (needs r1602). Gate `drmlib` runs `dma-resv.c`, `drm_exec.c`, `lib/xarray.c`,
`dma-fence-array.c`, `dma-fence-chain.c`, `buddy.c` next to drm_mm/rbtree/list_sort/dma-fence unmodified on the shim (119 checks,
25 mutants). Not yet: real `drm_device`/`drm_gem`/`drm_file` headers instead of the Bochs mini headers in `shim/include/drm`.

**Scope decision (Boss, 11.12.2026):** i915 and amdgpu have to run on ANY Intel/AMD hardware later, not only on our test
machines (HP KBL 8086:5916, Lenovo Renoir 1002:15e7); those are the first run tests, never a filter for what is compiled. So
the `i915` and `amdgpu` unit lists are the complete driver units of the pinned 6.12.101 tree: every chip generation and IP
block, display, power, KFD, ACP and GVT-g (the old amdgpu list dropped about 400 units of other ASIC generations, the old
i915 list dropped GVT-g). The only exclusions are KUnit/selftests and pure debug units (debugfs, tracepoint
instantiation) plus three dead files the pinned tree cannot build itself (no Makefile uses them, their headers are absent),
each with its reason in `compat/linuxkpi/units/exceptions.txt`; `units/<ladder>.excluded` shows what that leaves out (84
i915, 7 amdgpu units). The metric target is 100 % of the list; the ratchets were reset to the measurements above because the
lists grew (units_ok_min now counts against the larger list). Gate `lkpidrm` checks that the lists equal what
`tools/lkpidrm/mkunits.py` derives from the tree. `radeon` and `xe` (own drivers, newer Intel parts) are not covered yet.

"Headers missing" = found neither in the shim nor in the pinned set of real headers (`compat/linuxkpi/units/drm-hdr.txt`:
DRM family plus self-contained data-structure headers such as kfifo/seq_buf/stackdepot/ref_tracker/circ_buf/ascii85);
every other generic Linux header must come from the shim, so the list is the work list (the JSON of a run names them).
`undefined` is counted over the compiling units only, so it rises with `units_ok`: it is the shim function work list, not
a quality number; the one-way ratchets are `units_ok_min` and `headers_missing_max`. The amdgpu ladder now uses the
include directories its Kbuild files add (`LKPI_AMDGPU_INCLUDE_DIRS` in `flags.sh`); about 100 of the old 168 "missing
headers" were a missing `-I`, not a shim gap. The stage no longer merges `include/uapi/drm` over `include/drm` (both have a
`drm_fourcc.h`): uapi goes to the `last` side like the other user ABI.

Landed: gate `drmlib` (Linux `drm_mm.c`, `rbtree.c`, `list_sort.c`, `dma-fence.c` compiled unmodified and run on the shim
on the host; 34 checks, 8 mutants of the Linux files caught), gate `gembridge` (shim GEM objects as views of core buffer
objects: handle lifetime, one dma-buf per object, PRIME import identity, leak count, 7 mutants; plus the kernel-ABI
adapter `drm_gc_kernel.c` against a fake kernel, 3 more mutants), and the Firn side of the bridge
(`kernel/gfx/drm/gpucore/gcbridge.fi`): module ABI hooks `k_gc_gem_create/close/mmap_offset` and
`k_gc_register/unregister`; a linuxkpi driver registers as backend of the generic core (family `FAMILY_LKPI`,
`gcdev.unregister` on unload). The kernel builds with it and the `gpucore` QEMU gate stays green (32/0).
Not landed: a QEMU gate that loads a linuxkpi fake driver which creates a BO, maps it and executes through the core
(needs a module package and a bind device; the Firn code has not run with a real module yet), PRIME export/import over
the module ABI (adapter returns -ENOSYS), `drm_buddy` in `drmlib` (the allocator moved to `drivers/gpu/buddy.c` in this
tree, outside the `drmtree` pin: add it to the pin and recompute the hash), `dma-resv`, `drm_exec`, `drm_syncobj` host
tests, `ww_mutex`/xarray/idr runtime, `drm_syncobj`/`sync_file` bridge, thread/workqueue runtime for
`drm_sched`/`drm_gpuvm`, TTM skeleton.

**Core driven by a linuxkpi module (gate `gcbridge`, QEMU, 11.12.2026):** `compat/linuxkpi/gembridge/qemu/fakegc.c` is a fake DRM
driver on a QEMU pci-testdev. It registers as the core's backend (`k_gc_register`), owns a ring buffer through the GEM bridge
(`k_gc_gem_create/mmap_offset`, closed again on unload) and executes jobs on the CPU through two job-window hooks
(`k_gc_job_cmd`, `k_gc_va_ptr`). The complete 26-check guest suite of the native refgpu (`tools/drm/t_gpucore.c`: BO placement,
VM_BIND, queues, EXEC with waits/signals, fault, hang reset, unbind, PRIME between two clients, fd teardown) passes unchanged
against that backend. Counter-proofs: no module loaded, module unloaded again, mutant kernel whose register hook refuses.
PRIME over the module ABI stays `-ENOSYS` on purpose: core buffers are exported and imported by the core's own PRIME ioctls (the
suite shows it works with a linuxkpi backend); a module only needs `k_gc_prime_*` when a driver ioctl entry point of its own
exports a buffer, and the kernel has no module ioctl dispatch yet (that comes with the real `drm_driver` object).

## 9. Own GPU (later, own silicon)

1. **No linuxkpi, no Linux driver.** The kernel driver is native Firn code that implements the generic core
   (section 3.1) as a backend: BO placement in VRAM/system, VM page tables, queue rings or doorbells,
   fence interrupts, reset, scan-out planes (KmsOps). Firmware, if any, gets an open, documented ABI.
2. **The interface is the generic core, unchanged.** No own-GPU ioctl family beyond the generic one;
   Intel/AMD/NVIDIA keep their Linux-compatible families only because Mesa needs them (section 3.2).
3. **Userspace, two options:**

| | (A) own Vulkan driver from `lib/vulkan` | (B) own Mesa backend |
|---|---|---|
| Reuse | `lib/vulkan` 2893 + SWR 1589 + SPIR-V 3682 lines (fragment only, no loops/UBO/compute) **[measured]** | Mesa `vulkan/runtime` 58466, `wsi` 19883, `util` 7649, NIR 160483, SPIR-V->NIR 29487, zink 53259 lines **[measured]** unchanged |
| Must write | full SPIR-V front-end + optimiser, ISA compiler, Vulkan 1.3 runtime, WSI, GL on top | winsys on the generic uAPI (3-5k lines), Vulkan driver (comparable: asahi 21450, nouveau 32833, panfrost 37835), NIR->ISA backend (asahi 19401, broadcom 20058, panfrost 53477) **[measured]** |
| Effort to Vulkan 1.3 + GL | 150-250 pw | 60-100 pw |
| GL | Zink needs a near-complete Vulkan 1.2+ anyway | Zink for free |
| Language | Firn | C/Rust inside Mesa (upstreamable) |
| Verdict | only as CPU reference | **recommended** |

   `lib/vulkan` stays as CPU fallback ICD and as pixel oracle for the own backend.
4. **Before silicon:** `refgpu` from G1 is extended to execute the own ISA on the CPU (or as a QEMU device
   model), so kernel backend, winsys and Mesa backend are gated in CI years before hardware.
5. **Hardware wishes that keep the stack small:** per-process page tables (4-level, 4 KiB + 64 KiB pages),
   memory-write fences + MSI-X, user-mode queues with doorbells, engine reset per queue, KMS-like display
   engine with planes, no mandatory firmware or an open one, IOMMU-friendly DMA.

## 10. Testbeds

| Bed | What it proves | Limits |
|---|---|---|
| QEMU 7.2.22 virtio-vga-gl, virglrenderer 0.10.4, llvmpipe under Xvfb (today) | G0/G1/G3 correctness, dEQP ratchet, Firefox, compositor | no Vulkan (Venus needs newer QEMU/virglrenderer), no timing truth (CPU host GL) |
| QEMU >= 9.2 + Venus (G2, to build; version **[memory]**, verify) | Vulkan stack, zink, compositor on Vulkan | same timing limit |
| QEMU fake PCI ids (like `fakewlan fakequ`) | store auto-bind, owner switch, firmware serving for i915/nouveau/amdgpu packages | no real engine |
| HP / Surface / Dell / FLEI-ONE via bridge | real bring-up and timing | one-shot trial boots, safe-mode GPU crumb (r1341), serial + `/proc/gpu`; every test needs the device online |
| Boss VM (VirtualBox 7.2.22 on FLEI-ONE) | VMSVGA 3D (G6) | 3D level of the host unknown until r927 |

## 11. Risks

| Risk | Effect | Mitigation |
|---|---|---|
| linuxkpi base larger than estimated (locking, RCU, MM corners) | G3 slips | proof vehicle first (virtio-gpu, 5757 lines); lockdep-lite gate; one LTS pin (6.12) |
| Hangs instead of crashes on real silicon | lost device time | trial boots, GPU crumb in safe mode, hang logger, CPU path default |
| Licences (dma-buf, drm core parts GPL) | shipping | clean-room shim for GPL parts; ship only MIT/dual driver code; GPL-only drivers (virtio, v3d) test-only |
| Firmware redistribution (GSP, AMD) | packages | linux-firmware licences per blob in `sources.tsv`, pinned hashes |
| Rust-only drivers (nova, asahi, tyr) | future NVIDIA/Apple/Mali paths | stay on nouveau/panthor; revisit when the kernel can host Rust drivers |
| Version drift (6.12 -> later) | new GPUs (RDNA4, Xe2) need newer Linux | update per LTS as FreeBSD does; xe tail later |
| No AMD device, no CI GPU | untested code | AMD only after a device exists; CI proves correctness only |

## 12. Open Boss decisions (also as project needs)

1. Intel engines natively or via i915/linuxkpi? Recommendation: i915 via linuxkpi, native display stays.
2. AMD: wait for a device, or get one for testing? Recommendation: wait (no device among the Boss's machines).
3. GL only through Zink, or native GL drivers as gated exceptions (Haswell, VMs, VMSVGA)? Recommendation: exceptions allowed.
4. Own GPU userspace: own Mesa backend or own Vulkan driver from `lib/vulkan`? Recommendation: Mesa backend.

## 13. How the numbers were taken

- Linux 6.12.101 tree `/root/lkpi-src/tree612/linux-6.12.101`: `find <dir> -name '*.[ch]' | xargs cat | wc -l`;
  SPDX via `grep -rhoE 'SPDX-License-Identifier: ...'`.
- Mesa: `/root/fremdquellen/mesa-26.1.6.tar.xz` unpacked into `mktemp -d`, `.c .h .cpp .rs .py` lines per dir.
- osum: same `wc -l` over `*.fi` / `*.c` / `*.h` on main a3e4dd404; shim API presence by `grep -rl`.

## 14. Sources (read 10.12.2026)

- FreeBSD status report DRM drivers Q2 2026: https://www.freebsd.org/status/report-2026-04-2026-06/drm-drivers/ ; drm-kmod: https://github.com/freebsd/drm-kmod
- Haiku NVIDIA port: https://www.theregister.com/2025/03/28/haiku_linux_foss_nvidia_drivers/ , https://hackaday.com/2026/07/12/porting-the-nvidia-gpu-driver-to-haiku-for-3d-acceleration/
- Fuchsia Magma: https://fuchsia.dev/fuchsia-src/concepts/graphics/magma/design , porting guide https://fuchsia.googlesource.com/fuchsia/+/main/docs/development/graphics/magma/concepts/porting.md
- Redox graphics: https://doc.redox-os.org/book/ch04-09-graphics-windowing.html , Intel modeset: https://www.osnews.com/story/143952/redox-takes-first-baby-steps-towards-a-modesetting-driver-for-intel-graphics/
- Asahi: https://asahilinux.org/2026/02/progress-report-6-19/ , https://phoronix.com/news/apple-m3-linux-boot-to-kde
- NVK: https://docs.mesa3d.org/drivers/nvk.html , https://www.collabora.com/news-and-blog/news-and-events/nvk-enabled-for-maxwell,-pascal,-and-volta-gpus.html , https://phoronix.com/news/NVK-Vulkan-Video-Mesa-26.3
- Nova: https://rust-for-linux.com/nova-gpu-driver , https://www.phoronix.com/news/Nova-Driver-LPC-2026
- Intel xe force_probe on Tiger Lake: https://github.com/NixOS/nixos-hardware/issues/1278 , https://dgpu-docs.intel.com/overview/supported-hardware/xe-driver-gpus.html

## 15. Roadmap mapping (group GPU/Grafik, clean-up 10.12.2026)

- New stage items: r1411 G1, r1412 G2, r1413 G3, r1414 G4a, r1415 G4b, r1416 G4c, r1417 G5, r1418 G6, r1419 G7,
  r1420 G8, r1421 G9, r1422 G10. Each note lists the older items it absorbs (e.g. G1: r31, r958, r964, r963,
  r951, r1032, r1039, r987; G2: r33, r34, r35, r974, r933, r993; G6: r927; G8: r809).
- Closed as done (already on main): r921 (virtio-gpu uAPI), r924 (Mesa virgl + EGL + wayd dmabuf), r957 (Mesa build).
- Merged: r32 (old stage 3-6 umbrella) and r928 (own Haswell port) removed, replaced by G3-G7 / G4c.
- Parked in group "GPU/Grafik geparkt" until the Boss decides need 1 (section 12): native Intel engine work
  r27 r28 r119 r433 r608 r611 r805 r806 r808 r925 r1120-r1123 r610, and the kernel-internal virgl compositor
  r922 r923 r932 r938 r950 r952 r953.
- Stays as native display / prerequisite: r29 r30 r609 r612 r694 r889 r1259 r1350 (native Intel display is the
  safe fallback), dEQP items r1014-r1041, r960, r962, r973, r992.
- Moved out of the group (not GPU): WLAN r465-r473 -> Netz/WLAN; r223 r253 r265 r389 r488 r599 r673 r674 -> UI;
  r425 -> Store; r510 -> Speed; r840 r842 -> Store/OTA.
- Boss needs: Intel via i915/linuxkpi, AMD test device, Zink exceptions, own-GPU userspace (section 12).

## 16. Mesa route ladder to "a Mesa program draws a triangle on real Intel silicon" (18.12.2026)

Boss decision r1831 / ADR-D2: 3D runs through Linux i915 on linuxkpi plus Mesa (anv, iris, Zink); our own Intel code stays for
display, blit and compositor. The native 3D items (E2/E3/E4b/E4c/E4d: r28, r1781, r1790, r1812, r1899 and the older Geparkt
ones) are parked; do not continue them. Roadmap group `GPU/Mesa-Route`, one measurable acceptance per rung:

| Rung | Roadmap | Acceptance | State 22.12. |
|---|---|---|---|
| M1 i915 compiles and links on the host | r1920 | `lkpidrm` i915 undefined 1066 -> 0, then a link gate with 0 undefined | done 22.12.: 377/377 units, 0 headers missing, 0 undefined; gate `lkpidrmlink` links 451 objects with 0 undefined and 0 duplicate symbols **[measured]** |
| M2 real `drm_device`/`drm_file`/`drm_gem` headers, QEMU gate on the Linux names | r1921 (r1602, r1902) | `gcbridge` green with a real `drm_device`, PRIME/flink | done 22.12.: the shim has no DRM structure of its own, bochs and the gcbridge driver run on the unmodified Linux DRM core (section 3.2); 40 checks on files, handles, flink, PRIME, syncobj and vblank in QEMU and on the host **[measured]** |
| M3 Mesa builds | r1922 | gate `mesaintel`: iris + anv compile and link, every i915 ioctl they issue exists in the pinned 6.12.101 uAPI | green: 154 anv + 63 iris objects, `libvulkan_intel.so` 25 MB with the ICD entry point, 30 ioctls used, 0 missing **[measured]** |
| M4 i915 package loads in QEMU (fake PCI id) | r1923 | probe log up to the first MMIO access, clean unload | done 22.12.: gate `lkpii915load`: the unmodified driver (3.8 MB package) loads, reports `Found KABYLAKE/ULT (device ID 5916)`, reads its first register at BAR0+0x78000 (QEMU trace), stops, undoes everything (0 frames left on the host harness), loads again **[measured]** |
| M5 GETPARAM/QUERY at the device | r1924 | `chipset_id` right on Surface 9a49 / HP 5916, 0 hangs | needs the device |
| M6 GEM + EXECBUFFER2 | r1925 | `MI_STORE_DWORD_IMM` batch from ring 3 writes its marker, 100 runs, 0 resets | needs the device |
| M7 the triangle | r1926 | anv/iris renders into a dma-buf, readback within 2/channel at 100 samples vs the CPU reference, `vulkaninfo` says Intel | needs the device |
| M8 present + Firefox | r1927 | KMS flip, WebRender hardware, `fxscroll` median <= 16 ms, 1 h soak | needs the device |

Userspace side of M7/M8 (26.12., no silicon): package `mesa` (musl) with iris, anv, zink; measurement program
`t_gputri` (gates `gputri`, `gputrivirgl`); renderer choice in one place, `kernel/user/gpuenv.fi` (gate `gpuselect`):
hardware only on an i915 node whose dma-buf can be mapped (section 17, item 1). Commands for the device: `tools/mesa/README.md`.

The i915 ioctls Mesa's Intel drivers issue (what M5-M7 must serve, from `tools/mesa/uapicheck.py`): GETPARAM, QUERY, REG_READ,
GET_RESET_STATS, GEM_CREATE(_EXT), GEM_MMAP(_OFFSET), GEM_SET_DOMAIN, GEM_SET_CACHING, GEM_SET/GET_TILING, GEM_BUSY, GEM_WAIT,
GEM_MADVISE, GEM_USERPTR, GEM_GET_APERTURE, GEM_VM_CREATE/DESTROY, GEM_CONTEXT_CREATE(_EXT)/DESTROY/GETPARAM/SETPARAM,
GEM_EXECBUFFER2(_WR), PERF_OPEN/ADD_CONFIG/REMOVE_CONFIG.

Ladder numbers (`tools/lkpidrm/ladder.sh`): the i915 ladder now has `units/drmbase.libs`, the library units its Kconfig selects
(KMS/display helpers, TTM, buddy, dma-fence/resv, xarray ...), shared with amdgpu: 82 more units compile (387/387), and their
definitions stop counting as missing (1066 -> 750). The rest of the drop (750 -> 654) is real shim code: header inlines/macros
(`ERR_CAST`, atomics, `PCI_DEVFN`, `MKDEV`, list rcu, `swab*`, uuid/guid ...) and the `drmrt` units `bitmap.c`, `notifier.c`,
`strlib.c` with host tests (gate `drmlib` 52/0, 230 checks, 17 mutants of the new code).

M1 stage 2 (654 -> 433): (1) Subsystems Osum does not have are left UNSET in `kconfig_drm.h` instead of stubbed
(`CONFIG_DEBUG_FS`, `DRM_FBDEV_EMULATION`, `DRM_I915_GVT`, `PERF_EVENTS`, `BACKLIGHT_CLASS_DEVICE`, `OF`, `DRM_DISPLAY_DP_AUX_CEC`,
`DRM_PANEL_BRIDGE`, `HWMON`, `COMPAT`): the real headers then supply their CONFIG=n inlines, the driver code that needs the
subsystem compiles out as in a Linux build without it, and the Kbuild-guarded units are listed in `units/exceptions.txt`
(gate `lkpidrm` fails when one is set again). (2) Real Linux units added to `drmbase.libs`: `drm_writeback.c`, `drm_edid_load.c`,
`lib/zlib_deflate/*` (error-state compression). (3) Shared runtime written for the polled single stack with host tests on the
real jiffy clock (`hosttest/rt_deferred_paths.c`, 14 mutants in gate `lkpi80211`): `src/waitq.c` (wait-queue entries and wake
callbacks, bit/var waits), `src/hrtimer.c` (hrtimers on the jiffy wheel, `hrtimer_forward`), `src/tasklet.c` (tasklets on the
high-priority work queue, disable/enable/kill rules of kernel/softirq.c), completion/`schedule` additions in `sched.c`.
(4) Header inlines (`resource_size/contains`, `clamp_val`, `min_array`, `mem_is_zero`, `strtomem_pad`, `kref_put_lock`,
`refcount_dec_and_lock*`, `atomic_dec_and_lock_irqsave`, `in_interrupt` ...) with 8 more `inlines.c` mutants.
Groups still open at stage 2 (433; all of them are implemented now, see stage 3): drm.ko core API the shim must provide over the Osum kernel core (`drm_mode_object_*`, `drm_vblank_*`,
`drm_syncobj_*`, `drm_ioctl`/`drm_open`/`drm_read`/`drm_poll`, `drm_sysfs_*`, prime/dma-buf: ~110, depends on M2/r1602),
device model + sysfs (`device_add`, `class_create`, `driver_register`, `kobject_*` ~40), mm/folio/shmem/vmap/pin_user_pages (~90,
needs the GEM backing design of M6), i2c core + `i2c-algo-bit` (~10), uaccess/seq/random/kasprintf lib (~30), ACPI/PCI bus
(~25), GMCH GTT for gen2-5 (`intel_gmch_*`, 8), relay for the GuC log (6), kthread worker (6), `__divti3`/`__udivti3` (2).


M1 stage 3 (433 -> 0, measured 21.12.): the groups above are real runtime code in `compat/linuxkpi/shim/drmrt` (each with host tests and
mutants in gate `drmlib`, 67/0): workers/sscanf/int128, PCI config/iomap/rebar and the GMCH fallback, ACPI resource queries,
request_irq with a virtual irq_desc, sg tables and `dma_map_sg`, device/class/bus/component/platform model, files/anon_inode,
multi-order pages/folios/shmem/vmap, dma-buf, and the DRM core (mode objects, vblank, syncobj, device/file/event/PRIME). The
`CONFIG=n` header inlines cover relay, debugfs, CEC, OF. `single_open_size` and `kstrtoint_from_user` closed the last two. Ratchet
`units/i915.ratchet` is now 376 / 0 / 0. "undefined 0" means the units compile and every symbol they need is defined by the shim or by
the ladder's own units; it does not prove any behaviour on silicon.

M1 link gate and M2 (22.12.): linking the set found what a per-unit symbol list cannot see: 20 symbols defined twice (18 `drm_*`, the two module
entries), 2 symbols only the shim itself needed, an initcall nobody ran (the MIPI DSI bus was never registered), implicit declarations that `-w` hid
(`kasprintf`, `vmalloc_to_page` returned `int`, so pointers lost their upper half). DRM units are now compiled with implicit declarations as errors
(amdgpu still without: more than 100 left). Running bochs and the fake GPU driver on the real core then showed that `get_device`/`put_device` did not count and
that `devm_*` releases never ran at unload.

M4 (22.12.): the kernel module loader takes files and images up to 8 MiB now (was 2 MiB; i915 is 3.8 MB as a file, 2.3 MB loaded). `kernel_fpu_begin/end` save
and restore the vector registers of the calling task, and `closure.py` accepts vector instructions only in functions that call it. QEMU has no Intel GPU: the package
is built with `LKPI_TEST_PCI_ID` and binds the `edu` device. What M5 needs first: on the host harness, with a register window that is large enough, the probe ends at
`bridge device not found`. i915 reads the host bridge 00:00.0 (GMCH control, MCHBAR), but a module only sees the PCI function it is bound to, so
the module ABI needs a read-only config window of the host bridge for display drivers.

Ahead of M5 (22.12., QEMU and host only, no silicon):

- `/dev/dri` of a driver module goes through the kernel's DRM core (`kernel/gfx/drm/modfile`): ioctl, mmap, read, poll, PRIME and
  syncobj fds; gate `drmfiles` with the fake GPU driver.
- Stolen memory is reserved from the host bridge as Linux's early quirk does; on the host harness the i915 probe now gets past
  the GGTT mapping into GT and display init.
- A failed probe runs the driver's `module_exit` before `module_init` returns (the kernel frees the image right after).
- Package `lkpi-i915` for 8086:5916 with the pinned KBL DMC (`compat/linuxkpi/drmpkg.sh`); firmware is loaded from
  `/lib/firmware`, so installing it on a machine needs the driver feed.
- Display handover: before the probe of a display function the module claims the display (`kernel/gfx/drm/dispowner.fi`), the
  native Intel driver puts the plane back on the firmware framebuffer (`drv/gpu/intel/igtakeover.fi`) and refuses while its own
  engines run. `/proc/gpu` `owner=` names the driver only while the screen shows its buffer, else `kernel`. Gate `drm`. Not covered:
  the native stand-down on silicon and giving the display back to the native driver (needs a reboot).

Ahead of the first HP attempt (24.12., QEMU and host only; procedure and abort criteria in `docs/I915-HP-TRIAL.md`):

- `lkpi-i915` binds by itself at every start, after the desktop is up (`bind=auto` since 26.12.2026, proven on HP and Surface); it must be release signed.
- A bind that hangs (45 s with the TCO watchdog armed, else 90 s) or fails after it took over the display locks the
  package and restarts the machine; the next start has no i915 and the old picture. Gate `tools/bindrescue` with test
  drivers that move QEMU's standard-VGA scanout.
  A `drvctl load` runs with interrupts off, so the profiling NMI checks the deadline and a slow but healthy probe is
  left alone.
  A CPU that stops dead stays the hard-lockup detector's job (`tools/nmi`), with the TCO watchdog behind it.
- M5/M6 measurement program: `tools/drm/t_i915.c`, built and checked against a host stand-in by gate `i915probe`.

## 17. Desktop composition on the GPU: what is missing (26.12.)

State: the desktop composes on the CPU. `kernel/ui/wm/wmcompose.fi` (`compose_frame`, then `present_locked`) paints
into a RAM back buffer and flips it. A hardware-rendered Linux app is copied too: `wayd` maps the client dma-buf
(`wayd/wd_dmabuf.fi` `make_buffer`) and `wayd/wd_paint.fi` (`blit_sub`) reads it pixel by pixel into the window's
surface. The only GPU composition path, `wmdgpu` (`kernel/user/wmdgpu.fi` -> `sys/sysgpu.fi` ->
`drv/gpu/vgpu/vgpu3dwm*`), is virtio-gpu only and behind a boot word; it cannot be reused on i915.

Missing, in dependency order:

1. **Done (26.12.): buffers in user space.** The shim maps scattered pages (`map_capture.c`; before, every CPU mapping of an i915
   system buffer was refused) and serves mmap, lseek, poll and the sync ioctls of a dma-buf (`dmabuf_file.c`). `wayd` holds only
   the client whose frame is still being rendered and shows it when the fence fires, at most 100 ms later (gate `wayfence`).
   Waits inside the driver sleep outside the file-system lock (gate `drmfiles`, `wait_*`). Host proof on the unmodified driver: `lkpii915load` (`hosttest/gem_paths.c`); not run on silicon.
2. **Proven in QEMU (26.12.): a process that can run a GPU compositor.** A native Firn program opens the Vulkan loader of the
   existing musl package `mesa`: linked at 0x40100000 with `/lib/ld-musl-x86_64.so.1` as its interpreter, `std.dynlib` loads
   `libvulkan.so.1`, and `gpu.vk` + `gpu.vk_mem` run (Firn tests 2260 and 3080, 12 checks, on lavapipe). A glibc Mesa is not needed.
   It takes the Firn fix in `std.dynlib` that names the program (Mesa dereferences the name). Not run with anv on silicon yet.
3. **Window contents as GPU images.** wm windows are shm surfaces. `wayd` has to hand the wm the GEM handle instead
   of copying, the wm (or wmd) imports it, and fUi windows upload only damaged regions (as `wmdgpu` does).
4. **Scan-out.** Compose into a KMS framebuffer of the i915 device and page-flip it (the module owns the display
   once it is loaded, `gfx/drm/dispowner.fi`).
5. **Tiled modifiers** in `zwp_linux_dmabuf_v1` (today LINEAR only, `wd_dmabuf.modifier_is_usable`) and
   `wp_linux_drm_syncobj_v1`, once 3 works: both are optimizations.

Proposal: move composition into one user process
(wmd) on fUi's painter for all GPUs and retire `vgpu3dwm*`. The CPU path stays the fallback.

### 17.1 Measured on the HP (27./28.12., i915 Gen9.5, 1920x1080, Mesa 26.1.6 anv)

`tools/gpudesk/scanout_probe.fi` (branch `staff/orientos-my6hv2le`, not in main: its 6 raw pointer sites would raise the unsafecount ratchet), started by hand as root, 30 copies each, submit to queue idle:

| Copy from a host-visible Vulkan buffer into the lit scan-out | min | avg | max |
|---|---|---|---|
| full screen (1920x1080) | 3.7 ms | 4.4 ms | 5.2 ms |
| 400 full-width rows (one region) | 1.8 ms | 2.0 ms | 2.9 ms |
| 600x400 as one region per row | 4.3 ms | 6.2 ms | 17.3 ms |
| one row (fixed cost of submit + wait) | 0.55 ms | 0.58 ms | 0.70 ms |

- **Works:** `GETCRTC` + `GETFB2` + `PRIME_HANDLE_TO_FD` on card0 after `DROP_MASTER` give the scan-out as a dma-buf;
  anv imports it as a buffer (`gpu.vk_dmabuf`). `hw_cursor` stayed 1, dmesg showed no GPU hang or reset, the screen
  read back identical (0 pixels differing; one run had 25, taken to be a desktop repaint, not verified).
- **The process CPU clock equals the wall time of every copy.** Either that clock counts waiting or the wait burns CPU;
  find out before claiming a CPU saving.
- **A copy-only compositor (step A) gains little:** the CPU flush measured before was about 6.5 ms per frame on average.
  Copy full-width bands, never one region per row. The large gain has to come from composing on the GPU (step B).
- **Still open for step A:** the GPU cannot read the kernel's back buffer yet. Proposed: a generic module exporter that
  wraps the kernel's contiguous back-buffer pages in a dma-buf (the kernel keeps owning the pages, so a dying
  compositor frees nothing the kernel paints into), imported like the scan-out; cache coherency of that import on
  i915 is unproven. Then the `CP_PRESENT` hand-over, the 50 ms fallback, the pixel gate, and a Firn pin with
  `gpu.vk_dmabuf` and the `std.dynlib` fix.
- **Not run:** Surface (Gen12), any AMD or NVIDIA machine.

### 17.2 Decision (28.12.): step A is not shipped, step B comes next

- **Numbers.** Full frame 1920x1080 on the HP: GPU copy into the scan-out 4.4 ms average (5.2 max), CPU flush about
  6.5 ms average (another run, another damage area). The gain is at most about 2 ms per full frame, a single row costs
  0.58 ms of submit and wait, and composition itself would still run on the CPU. That does not pay for exporting the
  kernel's back buffer, a second present path and its fallback. No back-buffer exporter is built.
- **Step B needs window pixels on the GPU without a copy.** A window surface is a shared-memory object. The module's
  DRM nodes now take `OSUM_IOCTL_SHM_EXPORT` (`shim/include/osum/shmexport.h`): a writable shm descriptor in, a
  dma-buf over the same pages out (`drmrt/shm_export.c`, pin in `kernel/gfx/drm/modfile/modshm.fi`). The kernel
  keeps owning the pages, so a dying compositor frees nothing a client paints into. It is the same for every module
  driver. Gate `tools/drm/drmfiles.sh` (fake driver: CPU mapping of the dma-buf, lifetime, refusals).
- **userptr is not a way:** `pin_user_pages_fast` of the shim answers `-EOPNOTSUPP` (`drmrt/vmap.c`), so
  `VK_EXT_external_memory_host` cannot import a mapping.
- **The process CPU clock is not a CPU clock.** `do_clock_gettime` (`kernel/sys/sysproc/sysprocclock.fi`) answers
  every clock other than the realtime ones with the monotonic time, `CLOCK_PROCESS_CPUTIME_ID` and
  `CLOCK_THREAD_CPUTIME_ID` included (`getrusage` returns zeros). The equal numbers of 17.1 therefore say nothing about
  busy waiting; that is still unmeasured.
- **Unproven:** import of such a dma-buf into i915/anv on silicon, and cache coherency (client writes through cached
  mappings; an importer without LLC snooping would show stale lines). It needs a new kernel AND a rebuilt `lkpi-i915`
  package on the HP, with someone in front of the screen.

### 17.3 Window pictures and the window list (30.12.)

- Every window picture is a shared-memory object (`ui/wm/wmbuffer.fi`), so `OSUM_IOCTL_SHM_EXPORT` can reach any
  window, not only attached client buffers.
- The window list for a compositor is the table page (`WM_TABLE`), not a second op: `WM_COMP` / `CP_TAKE` republishes it
  and adds one damage word per window slot (word 400 + slot, `x0 | y0 << 16 | x1 << 32 | y1 << 48`), row word 11 bit 48
  says the alpha channel counts. A picture descriptor comes from `WM_BUFFD`; a new object number in row word 9 means
  "read all of it". Gate `shared`.
- **Open before a GPU compositor can use it:** `WM_BUFFD` hands out a READ-ONLY descriptor and the module's export
  wants a writable one (`drmrt/shm_export.c`, `modshm.pin`): either the export accepts read-only descriptors for a
  read-only dma-buf, or the attached compositor gets a writable descriptor. While a compositor is attached the kernel
  still composes into its back buffer; skipping that for a GPU compositor, and recomposing everything when it dies,
  is part of the same step.


### 17.4 Own composition in the kernel (30.12.)

- `CP_ATTACH(CP_F_OWN)`: the compositor puts the picture on screen itself. The kernel paints and presents nothing, hands
  damage over as before, and `CP_PRESENT` only reports the frame as shown (`ui/wm/wmown.fi`).
- Death, three missed 50 ms periods, the lock screen or the magnifier detach it and recompose the whole screen.
- Only this compositor gets a writable descriptor from `WM_BUFFD` (the module's dma-buf export needs one); it keeps
  descriptors it already holds after a detach.
- The fallback is only proven with a compositor that draws nothing (QEMU). A compositor that page-flips its own KMS
  framebuffer would keep the screen on a hang, and the kernel's repaint would stay invisible. Rendering into the lit
  scan-out buffer (17.1) avoids that; a page flip needs the kernel to take the CRTC back first.
- Screenshots read the kernel's back buffer, which is stale in this mode.
- `gpu.vk_dmabuf` is on Firn main (266f931dd); the pinned toolchain has it since 0.1.6271.

### 17.5 The compositor program (30.12., `tools/gpudesk`)

- One compute shader over linear buffers: backdrop, window pictures (opaque or premultiplied, window opacity),
  rounded corners and shadow. Composed off screen, then the damaged rows are copied into the lit scan-out.
- Gate `gpudesk` (lavapipe, three counter-proofs) proves scene, damage and shader. It needs a Firn with Vulkan compute.
- A window picture that cannot be imported, or a frame not done in 1 s, ends the process; the kernel takes over.
- **Not run on silicon.** Order on a device: a kernel and an `lkpi-i915` package from one build, a Firn release with
  `gpu.vk_dmabuf` and compute, `coherency` (expect "stale words 0"), then `gpudesk`.
- **Missing:** title bars and frames of decorated windows, glass, theme radius, re-attach after the lock screen or
  the magnifier, start at boot. **Firefox is still copied once by `wayd`:** its dma-buf is scattered memory and
  `WM_SETBUF` takes contiguous shared memory only, so the wm needs a window kind whose picture it never reads.
- **31.12.:** merged with the current tree. `wayd` no longer polls window events every 10 ms: `WM_EVENTFD` makes them a
  descriptor for `poll()`. Three open Wayland windows, idle, 5 s in QEMU: 12073 system calls before, 3112 after
  (`tools/wayland/input.sh` section 10). Frame times on silicon are still unmeasured.
- **31.12. (2):** decorated windows have frame, title bar and buttons (the painters of `wmd`, so there is one chrome
  implementation besides the kernel's), corner radius and shadow come from the theme words of the window table, and the
  compositor attaches again after the lock screen or the magnifier. `deskperf` measures both paths. Still missing:
  glass / blur, radius of undecorated windows, autostart, the Firefox window kind. The host test compares against
  values computed from the kernel's formulas, **not** against a kernel screenshot. The lines "Missing" above are
  replaced by this one.

### 17.6 Glass, blur and the pointer in gpudesk (31.12.)

- Taskbar and menus: the box blur, grain, rim and plate of `wmd_blurmath` run as integer passes of `compose.comp`; the
  host test compares them with the CPU functions pixel for pixel.
- Glass windows (`WS_GLASS`, today's app windows) use `lib/fui/frost` like the kernel: the frame below is read back and
  frosted on the CPU, so it is one extra submit per glass window and repaint. Cost on silicon: not measured.
- New in the window table: desktop colour (word 5), radius of frameless windows (row word 11, bits 52..59), look of a
  glass window (word 432 + slot).
- `tools/comp/chrome.sh` reports `chrome_windows=0` because the app windows are glass windows: the client paints frame
  and title bar, so there is no server chrome to compose. The gate needs a window that is not glass.
