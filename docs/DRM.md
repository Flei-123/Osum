# DRM: one GPU interface for Osum (state 15.11.2026, w-drm43)

Goal: one Linux-DRM-uAPI-compatible kernel DRM layer (`kernel/gfx/drm/`). Native Osum drivers AND the linuxkpi shim
(`compat/linuxkpi/`) register as backends of the same layer; libdrm/Mesa talk to `/dev/dri/card0` + `/dev/dri/renderD128`
with the standard ioctls. No second DRM implementation.

## 1. What already exists (read 15.11., not built in this round)
| Part | Where | State |
|---|---|---|
| linuxkpi shim, kernel-internal DRM for the driver | `compat/linuxkpi/shim/src/drm_core.c` (dev alloc/register/put), `drm_kms.c` (connector, modes, simple pipe, atomic check/commit, EDID), `drm_vram.c` (8 VRAM GEM objects, fb_create, XRGB/BGRX), `drm_fbdev.c` (in-module boot client: dumb buffer, fb, commit, paints 4-colour test picture), `pci.c`, `heap.c`, `printk.c`, `resource.c`, `string.c` (1543 lines C) | works for unmodified `bochs.c` (Linux 6.12.101, fetched + sha256-pinned, never in repo) |
| Shim to kernel seam | `compat/linuxkpi/shim/include/osum/osum_if.h`: `k_abi k_puts k_pcicfg_read k_pcicfg_write k_pcibar k_ioremap k_frames k_frames_free` | NO display/KMS export: the picture is painted by the shim itself, the kernel never sees the shim's framebuffer |
| Build / package / gates | `compat/linuxkpi/{fetch.sh,sources.tsv,build.sh,closure.py,pack.sh,hostbuild.sh,hosttest/,run.sh,gate.sh}`; tiers `native`/`compat` (`docs/DRIVER-TIERS.md`, `tools/tiers/run.sh`) | `run.sh`: QEMU bochs-display, tiers native+compat, screendump pixel-exact, unload/reload, counter-proofs |
| Display class (output only) | `kernel/gfx/displayclass.fi` `DisplayOps` (ready, present, panic_present, frames, vram, hw_cursor; kinds FB/VGPU/VMSVGA) | used by `gfx.fi`; no modes, no buffers, no clients |
| Native display drivers | `kernel/gfx/vmode.fi` + `fb/` (bochs VBE / GOP), `kernel/drv/gpu/vgpu/vgpu.fi` (virtio-gpu 2D), `vmsvga.fi`, `drv/gpu/intel/` (igmode/igflip/igflush, HP HD 620 plane flip) | each talks to `gfx`/`fb` directly; none exposes KMS objects |
| 3D experiments | `kernel/drv/gpu/vgpu/vgpu3d*.fi` (virgl capset/context/clear/draw, kernel-internal), `lib/vulkan/*.fi` (Firn software Vulkan on SWR), `tools/gpu3d` | not reachable through any device node |
| Userspace uAPI | none: no `/dev/dri`, no DRM ioctls, no GEM handles, no PRIME, no syncobj (t_procfs reports `path_dev_dri` GAP) | to build (section 3) |

## 2. Kernel seams found (where the new layer plugs in)
- **ioctl:** `kernel/sys/sys.fi` around line 1643: `SYS_IOCTL` goes to `sysioctl.owns/do_ioctl`, else `systerm.do_ioctl`. Add one route before systerm: file kind `K_DRM` -> `drm.drmioctl.dispatch`.
- **open:** `kernel/sys/sysfd.fi` FS_DEV branch (next to `devfs.is_fb` / `open_devfb`): `/dev/dri/*` -> `open_devdri` allocating `file.K_DRM` (new kind in `kernel/fs/file.fi`, ino = DRM client id, low bit = render minor).
- **mmap:** `kernel/sys/sysmem.fi` `map_fd`: `K_DRM` -> fake offset -> GEM object -> `map_shm_obj(state, me, shm, wok, len, prot)` (existing; same path as memfd). GEM pages = existing shm objects (`unixsock.shm_new_any/shm_grow/shm_set_size/shm_frame/shm_unref`), so no new allocator.
- **close:** `file.open_teardown` cannot import the DRM layer (cycle: `unixsock` imports `file`). Plan: leaf module `drm/drmgone.fi` (imports only `sync.atomic`) gets the closed client id from teardown; the DRM layer reaps GEM objects/fbs of gone clients at the next DRM call/open.
- **devfs:** `kernel/fs/devfs.fi` is 956 lines (if-chain of names). Put `/dev/dri` naming in a new `kernel/fs/devdri.fi` (lookup `dri`, `dri/card0`, `dri/renderD128`, readdir, attr N_CHR, `st_rdev` = makedev(226,0) / makedev(226,128) = `0xE200` / `0xE280` so libdrm's major check works). devfs readdir loop bound `node > D_KMSG` must become `node > D_LAST`.
- **locking:** run handlers under `sync.fslock.enter/leave` (nestable L_FS) until the fd/handle SMP race fix (r3684, `kernel/sync/fdlock.fi`) lands.

## 3. Stage 1 cut (one layer, backends registered)
Module layout `kernel/gfx/drm/` (built, repo licence GPL-2.0-only until the Boss decides):
| File | Job |
|---|---|
| `drmuapi.fi` | ioctl numbers ('d' = 0x64, nr), caps, struct offsets (below) |
| `drmioctl.fi` | dispatch: type check, `size = (req>>16)&0x3FFF`, copy_in if dir&1, handler by nr, copy_out if dir&2 (like Linux `drm_ioctl`) |
| `drmcore.fi` | VERSION, GET_UNIQUE, GET_CAP, SET_CLIENT_CAP, SET/DROP_MASTER |
| `drmclient.fi` + `drmgone.fi` | client ids, minor, reap |
| `drmgem.fi` | handle table -> shm object, size, fake mmap offset, CREATE/MAP/DESTROY_DUMB, GEM_CLOSE |
| `drmfb.fi` | ADDFB, ADDFB2 (XR24/AR24), RMFB, DIRTYFB |
| `kmsobj.fi` | GETRESOURCES, GETCONNECTOR, GETENCODER |
| `kmscrtc.fi` | GETCRTC, SETCRTC, PAGE_FLIP (no event yet: flag 1 -> EOPNOTSUPP), DIRTYFB, fb_gone |
| `kmsmode.fi` | modeinfo of the active backend (fake blanking, 60 Hz) |
| `kmsreg.fi` | `KmsOps` registry (`ready, width, height, refresh, scanout(shm, w, h, pitch), release, tag`), 4 slots, last ready backend wins |
| `kmsgfx.fi` | backend for every display `gfx` drives (vmode/bochs, virtio-gpu, vmsvga): scanout = copy GEM rows into `gfx.fb_draw_at` + `dirty_all` + `flush`; first scanout turns the console echo off, `release` restores it. Registered lazily at the first DRM open |
| later: `prime.fi`, `syncobj.fi`, `syncfile.fi` | PRIME fd<->handle (dma-buf as shm fd), syncobj binary + timeline, sync_file |

Shim reuse (no second DRM): add kernel exports `k_kms_register(ops)` / `k_kms_unregister` to `osum_if.h` + `kernel/lib/ksym.fi`. The shim's `drm_dev_register` registers its `drm_device` as a `KmsOps` backend whose dumb_create/fb_create/atomic_commit are the existing `drm_vram.c`/`drm_kms.c` functions; `drm_fbdev.c` stays the boot client only when no userspace master exists. Native backends (`kmsgfx`, later true per-driver KMS for vgpu/vmsvga/intel) register the same struct.

### uAPI struct layouts (x86_64, from Linux include/uapi/drm, byte offsets)
- `drm_version` (0x00, 64): ints major 0, minor 4, patch 8; name_len 16, name 24, date_len 32, date 40, desc_len 48, desc 56.
- `drm_get_cap` (0x0C, 16): capability 0, value 8. Caps: DUMB_BUFFER 1, DUMB_PREFERRED_DEPTH 3, DUMB_PREFER_SHADOW 4, PRIME 5, TIMESTAMP_MONOTONIC 6, ADDFB2_MODIFIERS 0x10, CRTC_IN_VBLANK_EVENT 0x12, SYNCOBJ 0x13, SYNCOBJ_TIMELINE 0x14.
- `drm_set_client_cap` (0x0D, 16); `drm_gem_close` (0x09, 8): handle 0.
- `drm_mode_card_res` (0xA0, 64): fb/crtc/connector/encoder ptrs 0/8/16/24; counts 32/36/40/44; min_w 48, max_w 52, min_h 56, max_h 60.
- `drm_mode_crtc` (0xA1 get, 0xA2 set, 104): set_connectors_ptr 0, count_connectors 8, crtc_id 12, fb_id 16, x 20, y 24, gamma_size 28, mode_valid 32, mode 36.
- `drm_mode_modeinfo` (68): clock 0; u16 hdisplay 4, hsync_start 6, hsync_end 8, htotal 10, hskew 12, vdisplay 14, vsync_start 16, vsync_end 18, vtotal 20, vscan 22; vrefresh 24, flags 28, type 32, name[32] 36.
- `drm_mode_get_encoder` (0xA6, 20): id 0, type 4, crtc_id 8, possible_crtcs 12, possible_clones 16.
- `drm_mode_get_connector` (0xA7, 80): encoders/modes/props/prop_values ptrs 0/8/16/24; count_modes 32, count_props 36, count_encoders 40, encoder_id 44, connector_id 48, type 52, type_id 56, connection 60, mm_w 64, mm_h 68, subpixel 72.
- `drm_mode_fb_cmd` (0xAE, 28): fb_id, width, height, pitch, bpp, depth, handle. RMFB 0xAF (u32).
- `drm_mode_crtc_page_flip` (0xB0, 24): crtc_id, fb_id, flags, reserved, user_data 16. `drm_mode_fb_dirty_cmd` (0xB1, 24).
- `drm_mode_create_dumb` (0xB2, 32): height 0, width 4, bpp 8, flags 12, handle 16, pitch 20, size 24. MAP_DUMB 0xB3 (16): handle 0, offset 8. DESTROY_DUMB 0xB4 (4).
- `drm_mode_fb_cmd2` (0xB8, 104): fb_id 0, width 4, height 8, pixel_format 12, flags 16, handles 20, pitches 36, offsets 52, modifier 72.
- Object ids share one namespace: plan connector 0x30, encoder 0x31, crtc 0x32, primary plane 0x33, fbs from 0x100.

## 4. Gates (planned)
- `tools/drm/run.sh`: musl C test in the unterbau harness (`tools/unterbau/image.sh` build_image/boot) + QEMU monitor screendump: VERSION, GET_CAP, GETRESOURCES, CREATE/MAP_DUMB, mmap + fill, ADDFB2, SETCRTC -> screendump pixel check; mutants: SETCRTC skipped = no picture, wrong mmap offset refused, closed fd reaps handles. Later libdrm `modetest` (musl) when libdrm is packaged.
- Stage 2 with the shim backend: `compat/linuxkpi/run.sh` extended: same C test against lkpi-bochs (compat tier) and the native backend (no package).

## 5. Status
- Stage 1 built (w-drm43, branch staff/orientos-mwi6u6t9): modules above + `kernel/fs/devdri.fi`; seams: `file.K_DRM` (29) + teardown -> `drmgone.mark`, devfs lookup/readdir/attr (`/dev/dri` dir, rdev 226:0 / 226:128), `sysfd.open_devdri`, `sys.fi` ioctl route by file kind, `sysmem.map_drm` -> `map_shm_obj`. Handlers run under `fslock`.
- Gate `tools/drm/run.sh` (static musl `t_drm.c`, `-append gfx`, screendump quadrants): 25/0 incl. counter-proofs (no SETCRTC = no picture, render node refused, closed fd reaps handles, bad mmap offset refused).
- Not yet: fstat of the DRM fd has no rdev (libdrm checks it), no fb listing in GETRESOURCES, no vblank/flip events, no planes/properties/atomic, the kernel desktop is not paused when a master scans out (only the console echo), shim not registered (r3726: Firn fn values vs C function pointers need a C-ABI trampoline in ksym).

## 6. Events, PRIME, syncobj (w-drm51, 17.11.2026)
- read/poll on K_DRM: `drmread.fi` (read = whole 32-byte events, EAGAIN when O_NONBLOCK, EINVAL below 32 bytes; poll = POLLIN when the head event is due). Per-client ring of 8 events in `drmevent.fi`.
- Virtual vblank: 60 Hz from `time.mono_ns` (`drmvblank.fi`), no hardware irq. Events carry their due time; `drmtick.fi` (called from the timer tick) kicks pollers when the next event is due. PAGE_FLIP with EVENT (and TARGET_ABSOLUTE/RELATIVE), WAIT_VBLANK (relative/absolute, EVENT, blocking), CRTC_GET_SEQUENCE, CRTC_QUEUE_SEQUENCE.
- Blocking ioctls (WAIT_VBLANK, SYNCOBJ_WAIT/TIMELINE_WAIT) return `drmwait.RETRY`; `drmioctl.dispatch` drops L_FS, sleeps in `sched.poll_sleep` and runs the handler again (no blocking under the lock).
- syncobj (`drmsync.fi` objects + handles, `drmsyncops.fi`, `drmsyncwait.fi`, `drmsyncfd.fi`): binary + timeline in one object (signaled flag + point), CREATE/DESTROY/WAIT/TIMELINE_WAIT/RESET/SIGNAL/TIMELINE_SIGNAL/QUERY/TRANSFER/HANDLE_TO_FD/FD_TO_HANDLE incl. sync_file import/export. fds are `file.K_SYNC` (30), closed fds reaped via `drmgone.mark_sync`. A syncobj without a fence behaves like Linux: wait without WAIT_FOR_SUBMIT is EINVAL.
- PRIME (`drmprime.fi`): handle -> `K_SHM` fd (same shm object as the GEM buffer, mmap works), fd -> handle dedups per client. Render nodes may use PRIME and syncobj.
- Gates: `tools/drm/ext.sh` (68 checks, counter-proof old kernel via KERNEL_OLD, `DRMX_SMP=4 DRMX_KARGS=smpfrueh`), `tools/drm/libdrm.sh` (pinned libdrm 2.4.124 built with musl: modetest -c + libdrm API test).
- Not yet: GPU fences from drivers (syncobj is CPU-signalled only), per-backend hardware vblank irq (see section 7).

## 7. Planes, properties, atomic, eventfd, vblank source (w-drm56, 17.11.2026)
- Planes: primary (0x33) + cursor (0x34) in `kmsplane.fi`/`kmscursor.fi`; client caps UNIVERSAL_PLANES + ATOMIC (`drmclient.fi`), CAP_CURSOR_WIDTH/HEIGHT (`drmcaps.fi`), legacy SETPLANE.
- Properties: registry `drmprop.fi` (type, FB_ID, CRTC_ID, SRC_*, CRTC_*, ACTIVE, MODE_ID, connector CRTC_ID), GETPROPERTY with enum/range/object/blob, OBJ_GETPROPERTIES with live values, blobs in `drmblob.fi` (CREATE/DESTROY/GET, mode blob).
- Atomic: `drmstage.fi` stages property writes, `drmatomic.fi` validates then commits; TEST_ONLY, PAGE_FLIP_EVENT, ALLOW_MODESET, no partial state on failure.
- SYNCOBJ_EVENTFD (0xCF): `drmsyncevent.fi`, fires when the point is signaled (immediately if already signaled).
- Vblank source: `kmsvbl.fi` keeps a sequence anchored to reported vblank timestamps (`kmsvbl.report(state, now_ns)` from a backend irq handler); without reports it is the 60 Hz `mono_ns` clock. Boot word `drmvblsim` feeds it a simulated 30 Hz source (`drmvblsim.fi`) for the gate. Backends still to call `report`: bochs (no vblank in QEMU), vmsvga, intel (PIPE_FRMCOUNT + DE irq), linuxkpi shim (`drm_crtc_handle_vblank` hook).
- Gates: `tools/drm/atom.sh` (74 checks incl. counter-proof old kernel and vblank rate 60/s vs 25/s with `drmvblsim`), `tools/drm/libdrm.sh` now also runs `modetest -p`.

## 8. virtio-gpu uAPI and sysfs device info (w-mesa-m0-m1, 30.11.2026)
- sysfs (`kernel/fs/procfs/pfsysdrm.fi`, hooks in `pfnode.fi`): static node table built at first `/sys` access from the PCI display device (`vgpu.bdf` first, else class 03:00 / 03:80). Trees: `/sys/dev/char/226:{0,128}/{uevent,dev,device/...}`, `/sys/class/drm/{card0,renderD128}/...`, `/sys/devices/pci0000:BB/0000:BB:DD.F/...`. Device dir: `uevent` (PCI_CLASS, PCI_ID, PCI_SLOT_NAME), `vendor`, `device`, `subsystem_vendor`, `subsystem_device`, `revision`, `class`, `config` (256 bytes), `boot_vga`, `subsystem` (symlink ending in `/pci`), `drm/{card0,renderD128}/{uevent,dev}`. These are real directories, not symlinks; `/sys/class` lookup is redirected to the table for `drm` (the `class` directory itself still lists only the static entries).
- virtio-gpu uAPI (`kernel/gfx/drm/virtgpu/`): `vgioctl.fi` (dispatch nr 0x41..0x4B, allowed on the render node), `vgcaps.fi` (GETPARAM, GET_CAPS from the device capsets), `vgcmd.fi` (wire commands: CTX_CREATE/DESTROY/ATTACH, RESOURCE_CREATE_3D/UNREF, ATTACH_BACKING with up to 4096 runs, TRANSFER_*_3D, SUBMIT_3D up to 256 KiB), `vgstate.fi` (per-client context id 0x40+client, host resource id 0x1000+GEM slot, ctx attach mask, sweep of resources whose GEM slot is gone). `DRM_IOCTL_VERSION` reports `virtio_gpu` 0.1.0 when the device negotiated VIRGL; `vgpu.negotiate` now always accepts VIRGL when offered. Backing = the GEM shm pages (runs merged), data chains use `vgpu.command_data`.
- Since the Mesa virgl build: EXECBUFFER FENCE_FD_OUT returns a signaled sync_file fd (submits are synchronous), RING_IDX is accepted, other flags are refused; the KMS flip of a virgl object pulls the host pixels first (`virtgpu/vgscan.fi`, TRANSFER_FROM_HOST of the fb box before `kmsreg.scanout`).
- Not done: RESOURCE_CREATE_BLOB, CONTEXT_INIT parameters (context is created, parameters ignored), PRIME sharing of virgl resources with another client, more than one GEM/shm object per BO limit (MAX_GEM 256, global USHM table).
- Gate: `tools/drm/virtgpu.sh` (`t_virtgpu.c`): sysfs checks (libdrm `drmGetDevice2` paths; the six card checks also pass on the Linux build host with real hardware), version name, GETPARAM, GET_CAPS, resource create/info/map/wait, virgl CLEAR red then blue with TRANSFER_FROM_HOST and pixel compare, refused cases, reap of closed fds (320 resources over 40 fds), counter-proofs: device without GL, old kernel (`KERNEL_OLD`).
- Command ring lock (r963): `L_VGPU` (`kernel/sync/vgpulock.fi`, reentrant, interrupts off while held) wraps `vgioctl.run`, `vgscan.pull`, `vgstate.sweep/client_gone`, `vgpu.present` and the wmdgpu syscalls `sysgpu.open/frame/read`. Open: modeset/resize paths in `vgpu.fi`, stress test with desktop + DRM client + present on several cores.
- Gate rows `vg_pattern_{tight,padded}_*`: known pixel pattern, TRANSFER_TO_HOST, clobbered backing, scan-out pull, pixel-exact compare; counter-proof `KERNEL_PREV` (see `docs/MESA-PLAN.md` section 11 for the harness finding about the striped `gtk,gl=on` window).
