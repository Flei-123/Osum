# What the kernel lacks to carry Linux apps (24.12.2026)

Measured with `tools/unterbau/t_linuxsurface.c` (one line per behaviour, same binary on Linux 7.0 as reference) and
`t_linuxdeep.c` (numbers and proofs of effect) in QEMU/KVM, 4 cores, 2 GiB, kernel a51961c3a. `ONLY="t_linuxsurface t_linuxdeep"
bash tools/unterbau/run.sh` repeats it. Older inventories (`LINUX-SYSCALL-VS-LINUXULATOR.md`, `LINUX-COMPAT-OPEN.md`) count
"not ENOSYS" as present; this one checks what the call does.

## Score

Of 378 behaviours that work on the reference host, 195 work here (51.6 %). The number weights a rare `/sys` file like a mount,
so use it as a ratchet, not as "half of all apps run". Syscall numbers alone: 311 of 364 probed answer. After r2091: 200 of 378 (52.9 %).
After r2093 (limits): 215 of 378 (56.9 %); the `l_*` lines were re-measured, the other areas not.

31.12.2026, whole probe re-measured with the reference run of the same binary (377 behaviours work there): 237 before
this round (62.9 %), 246 after it (65.3 %). Count only the probes that pass on both sides. The table below is the old split.

| area | works | of |
|---|---|---|
| paths under /proc | 97 | 132 |
| device nodes (reference is a container, few nodes) | 11 | 15 |
| process, security, debug | 16 | 23 |
| sockets | 29 | 44 |
| futex, scheduler, timers | 8 | 13 |
| files, inotify | 8 | 20 |
| memory mapping | 6 | 16 |
| paths under /sys (re-measured 24.12. after the device model, r2096) | 28 | 49 |
| table limits (after r2093) | 21 | 23 |
| namespaces, clone, mount | 2 | 29 |
| syscalls 457-471 | 0 | 14 |

## 1. Wrong answers (fix first: a program cannot fall back from these)

| finding | measured | consequence |
|---|---|---|
| none open from this measurement | | |

Fixed 31.12. (`tools/unterbau/t_unlinked.c`): a file read after `unlink` was empty (now kept until the last descriptor
or mapping goes, `fs/inodepin.fi`, `fs/fs/fscorphan.fi`); a large writable shared mapping was read into memory at once
and hung the machine (now by page fault, `sys/filemap.fi`); `ftruncate`/`fallocate` refused sizes over 4 GiB; shared
mappings are coherent with `read`/`write` since `docs/MMAP-SHARED.md`.

Fixed since the measurement (r2091, `t_linuxdeep` holds them): `clone(CLONE_NEW*)` and `CLONE_FILES` outside a thread group
are refused with EINVAL instead of faked, `CLONE_FS` shares cwd/root/umask, `CLONE_PIDFD` returns a pidfd, timerfd and POSIX
timers run on the high resolution timer, `st_nlink` counts links, inotify names go up to 255 octets. Open: POSIX timer overrun
is not latched at signal delivery (`sched/ptimer.fi`), a descriptor table is still not shared between processes.

## 2. Table limits

Since r2093 the big tables grow with the load (`mm/kwindow.fi`, `mm/pagevec.fi`; layout in `lib/kstate/kswin.fi`), and
`sched/rlimit.fi` answers and enforces the resource limits. The `l_*` lines of `t_linuxsurface` are gates (`tools/unterbau`).

| resource | before | now |
|---|---|---|
| tasks (processes + threads), whole system | 512 | 4096 |
| descriptors per process / open files, whole system | 512 / 1024 | 1024 soft, 4096 hard / 65536 |
| unix sockets / bound names | 128 / 64 | 65536 / 16384 |
| inet sockets / TCP connections | 128 / 64 | 8192 / 1024 |
| pipes; size of one | 512; fixed 4 to 64 KiB | 4096; up to 1 MiB (`F_SETPIPE_SZ`) |
| descriptors per epoll | 80 | the descriptor limit |
| inotify watches per instance, watched path | 24, 56 bytes | 4088, 488 bytes |
| unix datagram / seqpacket message | 3600 bytes | 212960 bytes |
| POSIX timers, whole system | 32 | 4088 |
| groups per process | 16 | 128 |

Still fixed:

| resource | here | Linux | why still so |
|---|---|---|---|
| path length | 1000 bytes (`ipc/uio.fi`), working directory 462 | 4096 | two paths share one page per CPU, many callers assume it |
| address space reservation | 255 GiB | 128 TiB | user space is one top-level page table slot |
| bound UDP ports in the network stack | 32 (`lib/net/stack.fi: UDP_SOCK`, found by reading, not measured) | 64 K | static queues in the stack |

## 3. Missing building blocks and who is waiting for them

| block | state | needed by |
|---|---|---|
| Namespaces (user, mount, pid, net, ipc, uts) + bind/tmpfs/devpts/overlay mounts, uid_map | absent, `unshare` = EPERM | bubblewrap, so Flatpak, Steam (pressure-vessel) and the Chromium sandbox; Docker |
| cgroup v2 + bridge/veth/netfilter | absent | Docker, Podman, systemd |
| Device model: sysfs classes, uevent netlink, `/run/udev` | done (`kernel/devmodel`, gate `devmodel`); no `/dev/bus/usb`, no `/dev/disk/by-*`, no udev rules | libusb needs `/dev/bus/usb`; installers need `by-uuid` |
| evdev `/dev/input/event*`, hidraw, uinput | done in QEMU (gate `devmodel`), not run on a laptop; no force feedback | gamepads, SDL, Steam Input, remote control tools |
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

1. Section 1, everything except the page cache (done, r2091).
2. Page cache with coherent mappings, together with the sleeping `L_FS` (one owner: same code).
3. Tables of section 2 as growing pools (done, r2093; rest of section 2 open).
4. D-Bus + portals, PulseAudio-protocol sound, xwayland-satellite (user space, can run in parallel).
5. sysfs classes + uevent + evdev.
6. Namespaces and mounts, then cgroup v2. Unlocks Steam, Flatpak and browser sandboxes at once.
7. ELF32 and ntsync; IPv6, FUSE, tun, kvm as apps ask for them.

GPU runs as its own track (docs/MESA-PLAN.md).
Not measured here: real hardware beyond `/dev` and `/sys/class` listings, and which app fails at which gap; each needs its own app gate (r2002).
