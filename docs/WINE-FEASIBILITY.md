# Wine / Proton on Osum: feasibility (20.11.2026)

Method: Wine 11.0 (Alpine 3.24 package, musl, new-WoW64 build: `x86_64-unix`, `x86_64-windows`, `i386-windows`) was read at source level (gitlab.winehq.org master), traced with `strace -f` on Linux (`wine cmd /c echo`) and started inside Osum under QEMU (`tools/linuxapps/wine-gate.sh`, prep: `tools/linuxapps/prep-wine.sh`).

## Result in Osum today (QEMU KVM AHCI, main d741c6ba9, 29.11.2026)

| step | result |
|---|---|
| `wine --version`, `wineserver --version` | ok |
| fresh prefix in the guest (`wineboot --init`, ~800 DLL copies, full `wine.inf` update) | ok, 40 s (20.11.: ~390 s) |
| `wine64 cmd /c echo` with the prebuilt prefix (`mkprefix.sh`, timestamp synced) | 9.8 s (20.11.: 144-339 s) |
| mingw `hello.exe` | ok, 0.25 s (`tools/linuxapps/wine-gate.sh` 5/5 green) |
| `wine64 notepad` on wayd (winewayland) | green (E2) but flaky, see Open: real 760x570 window, typed text, Ctrl+S Save As dialog, `C:\saved.txt` holds `hello world!`, Notepad exits with rc 0 after Alt+F4 (`tools/linuxapps/wine-notepad.sh`, launcher `tools/linuxapps/winerun.sh`); guest boot to visible window ~40-60 s, whole run 3 min |

What changed since the 20.11. red state (measured, not guessed):
- Kernel: pipe table, descriptors of killed tasks, exec/fork/futex/socket work of the last days. `wine64 cmd /c echo` with the same prefix went 217-339 s -> 39.6 s (1 and 4 cores equal).
- Prefix stamp: `.update-timestamp` stores the host mtime of `wine.inf`; mkfs stamps every inode with the build time, so the guest never matched and the first start re-ran the whole `wine.inf` update (rundll32, 19 s of 40 s; the update also starts a 32-bit helper that dies, see below). The launcher writes `busybox stat -c %Y /usr/share/wine/wine.inf` into the stamp: 39.6 s -> 9.8 s.
- Serial `fremdtrace` + IDE PIO made the same start 4-8x slower and let `services.exe` time out (`Winedevice1`/`PlugPlay`/`RpcSs` failed to start, notepad waited for the boot event). The gates now boot without `fremdtrace` on AHCI.
- Explorer: `get_desktop_window` starts `explorer /desktop` and waits 10 s for input idle (win32u/winstation.c), a cold guest needs ~10 s for the driver and ~12 s more for the display devices. The gate starts explorer first, polls its log for the `winewayland` load and settles 12 s before launching the app.

Timeline of `wine64 cmd /c echo` with `+timestamp,+process,+loaddll` (d-run, before the stamp fix): loader + wineserver 5.5 s, wineboot to services 5 s, services/winedevice/plugplay/svchost/rpcss 3 s, `wine.inf` update 19 s, control.exe 5 s, cmd 0.3 s.

Open:
- Flake (measured 29.11., same on main d741c6ba9 and 304d7fe11): in 3 of 12 Notepad runs the wineserver aborts right after the Notepad window appears with `Assertion failed: (__seq & 1) != 0 (server/queue.c: set_queue_bits: 744)`; Notepad then hangs and no typing arrives. The assert is the `SHARED_WRITE_BEGIN` check of Wine 11.0 (`server/file.h`): the shared-object sequence counter of a queue is odd, but the single-threaded server never leaves a write section open (all 8 sites in `queue.c` are plain stores). So the session memory (`mmap(MAP_SHARED)` of an unlinked temp file) changed under the server. Exactly one wineserver runs (`servers=1`). All 3 failing runs had a fast explorer start (driver after 10 s, host load < 40), 8 passing runs 10-18 s (one 10 s run passed), so it is timing dependent, not deterministic. Kernel leads (not proven): `kernel/sys/sysmem.fi` LCSH keys a shared object by (inode number, first page) only (inode reuse after unlink gives a stale object), writes back at munmap/exit of any mapper, `unixsock.map_release_all` runs from both `sock_close_all` (owner) and `hook_task_release` (task slot), `map_fork_lazy` copies only lazy records. A freed object with live mappings would show exactly this: arbitrary sequence values. The gate retries the run up to `NP_ATTEMPTS=3` times on this assertion and prints `attempts=` / `wineserver_assertions=`; the `NP_TYPE=0` counter-proof stays strict (`inconclusive` when every attempt asserts). Next step: a user-space probe in `tools/unterbau` (unlinked temp file, MAP_SHARED writer with a seqlock, readers that fork and exit, SMP1/SMP4) plus a kernel counter for shared objects freed while mapped.
- 32-bit Windows (WoW64): the update spawns a 32-bit helper whose `alloc_fs_sel` runs `int $0x80` (`set_thread_area` = 243); Osum has no gate on vector 0x80 and kills it with #GP (`user fault: vector=13 err=0x402`). Harmless for 64-bit programs, blocker for E3. Since the compat32 work (gate `compat32`) the vector has a gate, so this helper no longer faults there; Wine itself has not been re-run yet.
- The Notepad window has two title bars: wayd's server-side bar and Wine's own caption (winewayland does not use xdg-decoration). Dragging works through the wayd bar.
- Missing optional protocols (logged as `err:waylanddrv`): `zwp_pointer_constraints_v1`, `zwp_relative_pointer_manager_v1` (games), `zwp_text_input_manager_v3`, `zwlr_data_control_manager_v1`, `xdg_toplevel_icon_manager_v1`. `libvulkan.so.1` is missing in the guest (Vulkan clients only).
- Store package: the launcher exists (`tools/linuxapps/winerun.sh`: copies a prefix template when the prefix is missing, syncs the `wine.inf` stamp, starts `explorer /desktop` once, polls its log for `winewayland`, settles, then execs `wine64 <program>`; the Notepad gate runs through it). Not built yet: the package itself (Alpine `wine` closure is ~700 MB), the prefix template (`mkprefix.sh` output) and a registry row.

## Re-measured 31.12.2026 (QEMU KVM AHCI, branch staff/orientos-mybkavxt)

- On main f95fb92eb the gate was red (3 of 5): `unlink` of an open file made its size 0, so wineserver died with SIGBUS on its first shared mapping. Fixed in the kernel by a718b3ed1 (gate `unterbau`, `t_unlinked`).
- With the fix `wine-gate.sh` is 9/9 as expected: prefix (36 s), 64-bit console and mingw program, 32-bit program, `msiexec /i` of a 32-bit installer and running the installed program. `fixed-base32` stays expected red: a 32-bit EXE without relocations needs 0x400000, process memory starts at 1 GiB (`status c0000018`).
- Notepad: window, typed text and saved file are right; Alt+F4 no longer ends it (rc=143 by timeout), cause unknown.
- Store package `wine` (`store-apps.tsv` + `store-extra/wine.sh`): 809 MB unpacked in 76 parts. From exactly its content a 32-bit program ran and `uninstaller` (the start entry) opened its install file dialog. `winefile` crashes on real Linux too, so it is not the entry. Not published, installation through the store not tested.
- Windows programs using Vulkan need the loader and an ICD: the package carries `vulkan-loader` and lavapipe (`tools/linuxapps/store-extra/wine.apks`), so they render in software. A hardware ICD is untested.
- The Daidalos runtime (an exported `.exe`, 1280x720) showed no window because `wayd` held back the oversized first buffer and winewayland never attaches its parent surface again (gate `wayfit`). Its menu text is missing in QEMU; cause unknown.
- `Alt+F4` does not reach Wine: the window manager takes the key and then does nothing for a frameless window (`kernel/ui/wm/tiling.fi`, `A_CLOSE_WIN` requires a decorated window).
- CODESYS: not tried (no installer at hand).

## What Wine needs (source-verified unless marked)

| area | Wine uses | Osum |
|---|---|---|
| IPC | AF_UNIX stream socket to wineserver, fd passing via `sendmsg`/`recvmsg` SCM_RIGHTS (ntdll/unix/server.c) | present (scmrace gate) |
| wineserver loop | `epoll_create`/`epoll_ctl`, `poll`, `fcntl(F_SETLK/F_GETLK)` file locks (server/fd.c) | present |
| sync | `futex` FUTEX_WAIT/WAKE_PRIVATE; `/dev/ntsync` ioctls when `linux/ntsync.h` exists (sync.c) | futex present; ntsync device missing (optional, Wine falls back to wineserver) |
| foreign process memory | `process_vm_readv/writev`, ptrace fallback (server/ptrace.c) | both present |
| TEB | `arch_prctl(ARCH_SET_GS/GET_GS/SET_FS)` | present |
| signals | SIGSEGV/SIGUSR1/SIGSYS handlers `SA_SIGINFO\|SA_RESTART\|SA_ONSTACK`, `sigaltstack`, `tgkill` | present (not stress-tested with Wine) |
| memory | many `PROT_NONE`+`MAP_NORESERVE` reservations, `MAP_FIXED`/`MAP_FIXED_NOREPLACE`, `MAP_SHARED` file view at fixed 0x7ffe0000, `madvise(DONTNEED)`, `mprotect`, optional `userfaultfd`+`/proc/self/pagemap` | **BLOCKER**: fixed maps only in Osum windows, no fixed file `MAP_SHARED` |
| 32-bit apps (WoW64) | compat-mode code segment, `modify_ldt`/`set_thread_area` for the 32-bit TEB, selectors read at run time (no hard-coded 0x23/0x33) | in the kernel since the compat32 work (gate `compat32`): Linux selectors 0x23/0x2B/0x33, `int $0x80` with `set_thread_area`/`get_thread_area`/`modify_ldt`, signals out of compat mode; Wine not re-run yet |
| graphics | winewayland.drv needs libwayland-client, wayland-egl, EGL, xkbcommon (dlls/winewayland.drv/Makefile.in); Vulkan through the host ICD | `wayd` exists (16 clients); Vulkan ICD exists (tools/vulkan, SWR/lavapipe path); EGL/wayland-egl not verified |
| GPU for games | DXVK (D3D9-11 to Vulkan), VKD3D-Proton (D3D12 to Vulkan) | needs a usable Vulkan driver; today software only (SWR: 31 ms/frame at 1240x720 on 1 core) |

## Blockers, ranked

| # | blocker | effort | note |
|---|---|---|---|
| 1 | Arbitrary fixed mappings below 2 GiB and at the top of the 47-bit space; fixed file `MAP_SHARED` | done for the 64-bit console and Notepad path (t_sessionmap green); a full per-process VMA table is open | every Windows program, even a console `.exe`, needs 0x7ffe0000 (user_shared_data is part of the Windows ABI) |
| 2 | Stable multi-process Wine (wineserver + clients, SMP) | M | startup runs equal on 1 and 4 cores (39.6 s vs 41 s); longer soak not run |
| 3 | 32-bit Windows apps: compat mode, LDT | L | skip for 64-bit-only first |
| 4 | Display: winewayland on wayd (+ EGL or null-GL path) | M | done for Notepad (software path, no EGL) |
| 5 | Vulkan with real GPU for DXVK/VKD3D | L (G-012) | software Vulkan is too slow for games |
| 6 | Steam/Proton: glibc runtime, pressure-vessel (bwrap: user+mount namespaces, `pivot_root`), `futex_waitv` | L | Proton fsync needs `futex_waitv`; ntsync alternative |

## Licences (checked)

| component | licence | source |
|---|---|---|
| Wine | LGPL 2.1 or later | `LICENSE`, `README.md` in wine master |
| DXVK | zlib | GitHub licence API |
| VKD3D-Proton | LGPL 2.1 | GitHub licence API |
| Proton (Valve glue) | BSD-style (`LICENSE.proton`), contained components keep their own licence | `LICENSE`, `LICENSE.proton` in Proton repo |
| Winetricks | LGPL 2.1 | GitHub licence API |

All run as separate user-space programs: no conflict with the GPL-2.0-only kernel; ship as separate package with source offer (LGPL).

## Stages

| stage | goal | needs | status |
|---|---|---|---|
| E0 | Wine loader starts | ELF/musl/libwine | done: `wine --version`, `wineserver --version` green in `wine-gate.sh` |
| E1 | 64-bit console PE (`cmd /c echo`, mingw hello.exe) | blocker 1, prefix creation (wineboot) | done: gate 5/5 green |
| E2 | Notepad (user32/gdi32) | E1, winewayland on wayd, fonts | done: gate `wine-notepad.sh` green (window, typing, Save As, file content, counter-proof) |
| E3 | 32-bit apps + Vulkan/DXVK hello triangle | blockers 3, 5 | assessed, see E3 section |
| E4 | Steam/Proton game | blocker 6 + E3 | open |

ArtCraft: no source in the repo. Web search (20.11.2026) says: Rust + Tauri desktop app (storytold/artcraft), Windows/macOS downloads, Linux built from source; licence information conflicts between sources, backend is a separate repo. A Tauri app on Linux needs WebKitGTK (a Linux-native route, not Wine); the Windows build would need WebView2 under Wine (not assessed).

## E3 assessment (20.11.2026, desk study + repo facts, nothing run)

32-bit (WoW64): Wine 11 new-WoW64 runs 32-bit code inside the 64-bit process (compat-mode far jump). The kernel side of that exists (see `kernel/sys/compat32/README.md` and `tools/compat32`): user segments, TLS slots and LDT saved per task, `int $0x80` for the three segment calls, signal frames that name and restore CS/SS. Still open before Wine counts as working: run a 32-bit Windows program under Wine (stage 3), fixed maps below 4 GiB, ptrace showing the real CS of a task stopped in compat mode.

Still needed for the Steam client (it is a 64-bit program in a container, but keeps 32-bit helpers and games): ELF32 loader and i386 `ld.so`, the i386 system call table with 32-bit structures, i386 signal frames and `sigreturn`, addresses below 4 GiB for those processes (stage 2); user and mount namespaces; a real GPU driver with 32-bit Mesa.

Vulkan: DXVK README lists no minimum Vulkan version and no required extensions (needs a recent driver; `VK_EXT_graphics_pipeline_library` optional). vkd3d-proton needs Vulkan 1.3, full descriptor indexing (>= 1,000,000 UpdateAfterBind descriptors), `samplerMirrorClampToEdge`, `shaderDrawParameters`, `VK_EXT_robustness2`, `VK_KHR_push_descriptor`. Our ICD is exercised with API 1.1 (tools/vulkan/client.c) and a 1.3 draw client (tools/vulkan/draw.c, 7 draws against lavapipe); descriptor indexing, robustness2 and push descriptors are not verified. Wine's `winevulkan` also needs `libvulkan.so.1` in the guest (`err:vulkan:vulkan_init_once Failed to load libvulkan.so.1` in the Notepad run) and a WSI surface through winewayland, which does not load yet.

Blockers in order: (1) a Wine run on the new 32-bit kernel support (`int $0x80`, `set_thread_area`, `modify_ldt` exist), (2) libvulkan loader + ICD feature set for vkd3d-proton, (3) real GPU for playable speed.

## Opening a downloaded .exe (02.01.2027)

Path: Explorer, desktop, `open` and the portal (Firefox "Open File") all call `kernel/user/handler.fi`. Without Wine,
`/bin/openhelp` asks to install it from the Store and opens the file when the Store job has finished. Gate `openfile`.

Graphics: the package carries `mesa-vulkan-intel` and `mesa-vulkan-ati` beside lavapipe (`store-extra/wine.apks`); the
Vulkan loader picks the card's driver when the program sees a `/dev/dri` render node, else lavapipe. QEMU has no such
card, so only a device can show: that the render node exists for the Wine process, that `vulkaninfo`-level device
creation works on ANV with our i915, that winewayland presents its images through wayd, and the frame rate.
