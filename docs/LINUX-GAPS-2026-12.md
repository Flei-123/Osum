# What the kernel lacks to carry Linux apps (24.12.2026)

Measured with `tools/unterbau/t_linuxsurface.c` (one line per behaviour, same binary on Linux 7.0 as reference) and
`t_linuxdeep.c` (numbers and proofs of effect) in QEMU/KVM, 4 cores, 2 GiB, kernel a51961c3a. `ONLY="t_linuxsurface t_linuxdeep"
bash tools/unterbau/run.sh` repeats it. Older inventories (`LINUX-SYSCALL-VS-LINUXULATOR.md`, `LINUX-COMPAT-OPEN.md`) count
"not ENOSYS" as present; this one checks what the call does.

## Score

Of 378 behaviours that work on the reference host, 195 work here (51.6 %). The number weights a rare `/sys` file like a mount,
so use it as a ratchet, not as "half of all apps run". Syscall numbers alone: 311 of 364 probed answer.

| area | works | of |
|---|---|---|
| paths under /proc | 97 | 132 |
| device nodes (reference is a container, few nodes) | 11 | 15 |
| process, security, debug | 16 | 23 |
| sockets | 29 | 44 |
| futex, scheduler, timers | 8 | 13 |
| files, inotify | 8 | 20 |
| memory mapping | 6 | 16 |
| paths under /sys | 13 | 49 |
| table limits | 5 | 23 |
| namespaces, clone, mount | 2 | 29 |
| syscalls 457-471 | 0 | 14 |

## 1. Wrong answers (fix first: a program cannot fall back from these)

| finding | measured | consequence |
|---|---|---|
| No page cache behind writable `MAP_SHARED` file mappings | `read()` does not see a store, the mapping does not see a `write()`, and `munmap` writes the stale page back: the `write()` is LOST | data loss in databases and anything that mixes both; suspect for the wineserver seqlock assert (r862), not proven |
| `clone(CLONE_NEW*)` succeeds without a namespace | all seven kinds; a `CLONE_NEWUTS` child renamed the real host | a sandbox believes it is isolated; must be EPERM/EINVAL until it is real |
| `clone(CLONE_FS)` / `CLONE_FILES` without `CLONE_VM` ignored | cwd and descriptors not shared | Chromium zygote helper (r1991) |
| `CLONE_PIDFD` ignored | pidfd stays -1, no error | process supervisors |
| timerfd and POSIX timers run on the 100 Hz tick | 4 ms period: 100 periods take 992 ms (Linux 400 ms); 1 ms POSIX timer fires after 10.3 ms | frame pacing, audio, games; `nanosleep`/`poll`/futex are already exact to about 0.1 ms |
| `st_nlink` stays 1 after `link()` | nlink=1 | tar, rsync, git, package managers |
| inotify name cut to 15 characters | `a-long-file-nam` | file watchers open the wrong name |

## 2. Hard table limits

| resource | here | Linux default (order of magnitude) | effect |
|---|---|---|---|
| tasks (processes + threads), whole system | 512 | tens of thousands | one browser plus one Electron app |
| descriptors per process / open files, whole system | 512 / 1024 | 1024 soft, up to 1 M / millions | same |
| unix sockets, whole system | 128 | limited by descriptors | every D-Bus, Wayland and Chromium channel takes some |
| inet sockets / TCP connections | 128 / 64 | limited by memory | browser + sync + chat |
| descriptors per epoll | 80 | millions | servers, Chromium network process |
| inotify watches, path length | 24 per instance, 56 bytes | 8192 and more, 4096 bytes | VS Code, GTK file monitors, build watchers |
| unix datagram / seqpacket message | 3600 bytes | about 200 KB | Chromium IPC, systemd-style notify |
| path length | 1000 bytes | 4096 | node_modules, Wine prefixes |
| POSIX timers | 32 | thousands | |
| writable shared file mapping | 8 MiB | address space | LMDB, browser caches |
| address space reservation | 255 GiB | 128 TiB | V8 sandbox and sanitizers reserve 1 TiB and more |
| `ftruncate` | 4 GiB | 16 TiB (ext4) | large game files, disk images |
| groups per process | 16 | 65536 | |

## 3. Missing building blocks and who is waiting for them

| block | state | needed by |
|---|---|---|
| Namespaces (user, mount, pid, net, ipc, uts) + bind/tmpfs/devpts/overlay mounts, uid_map | absent, `unshare` = EPERM | bubblewrap, so Flatpak, Steam (pressure-vessel) and the Chromium sandbox; Docker |
| cgroup v2 + bridge/veth/netfilter | absent | Docker, Podman, systemd |
| Device model: sysfs classes, uevent netlink, `/run/udev` | only `/sys/class/net` and drm | libudev users: PipeWire, SDL, libinput, Mesa device lookup |
| evdev `/dev/input/event*`, hidraw, uinput | absent, also on both laptops | gamepads, SDL, Steam Input, remote control tools |
| `/dev/snd` (the PulseAudio socket exists: `/bin/pulsed`, r2097) | no ALSA device; ALSA programs need the `alsa-pulse` plugin | programs that open the hardware directly |
| Secret Service and screen-sharing portals (buses, FileChooser, OpenURI, Settings and Notifications are served since r2094, `kernel/user/portal`) | absent | saved passwords (r2108), screen sharing |
| X11 (served since r2095 through `xwayland-satellite`, package `runtime-x11`, gate `tools/x11`; software rendering only) | no GLX acceleration | 3D X11 programs and games |
| GPU: dma-buf, syncobj, Mesa on i915 | i915 port builds, never ran on hardware | 3D, Blender, games, video decoding |
| Page cache + dentry cache in the kernel, sleeping file system lock | absent (`L_FS` spins) | everything under disk load (r445, r202) |
| ELF32 + 32-bit libraries, `/dev/ntsync` | compat segment only | 32-bit Windows and Steam games; ntsync is speed, not function |
| IPv6 | absent (`EAFNOSUPPORT`) | some networks and VPNs, localhost on `::1` |
| FUSE, `/dev/net/tun`, `/dev/kvm`, loop | absent | AppImage (mounts itself), sshfs, VPN clients, Android emulator, VMs |
| `clone3`, `rseq`, `io_uring`, `userfaultfd`, landlock, bpf | ENOSYS | programs fall back today: low priority |

Wayland: compositor, shm, seat, output, xdg-shell, subcompositor, data device, viewporter, decoration, cursor-shape, dmabuf,
text-input v1 and, since r2098, xdg-output, fractional-scale, presentation time, xdg-activation, primary selection, text-input v3
(focus only: there is no input method) and idle inhibit (gate `wayproto`). Missing: pointer constraints and relative pointer (r865).

## 4. Short cuts that hold

- X11 without writing an X window manager: `xwayland-satellite` is a normal Wayland client. Measured with 0.8.3: besides
  xdg-shell, viewporter and the core interfaces it needs `wl_output` version 4, it panics without the output's name.
- Syscall count is not the bottleneck: Loupe (arXiv 2309.15996) needed 148 syscalls for 116 applications.
- D-Bus: ship the reference daemon plus a portal backend that talks to `dialogd`/`orientbus` instead of a new implementation.

## 5. Order

1. Section 1, everything except the page cache (small, independent).
2. Page cache with coherent mappings, together with the sleeping `L_FS` (one owner: same code).
3. Tables of section 2 as growing pools.
4. D-Bus + portals, PulseAudio-protocol sound, xwayland-satellite (user space, can run in parallel).
5. sysfs classes + uevent + evdev.
6. Namespaces and mounts, then cgroup v2. Unlocks Steam, Flatpak and browser sandboxes at once.
7. ELF32 and ntsync; IPv6, FUSE, tun, kvm as apps ask for them.

GPU runs as its own track (docs/MESA-PLAN.md).
Not measured here: real hardware beyond `/dev` and `/sys/class` listings, and which app fails at which gap; each needs its own app gate (r2002).
