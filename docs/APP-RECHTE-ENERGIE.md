<!-- SPDX-License-Identifier: GPL-2.0-only -->
# App rights & energy modes (W-APPRIGHTS, 15.10.2026)

Goal: apps like on Android/HyperOS. Per app: own rights, own energy mode, an "App info" page
(storage, network use, battery share, permissions, notifications, Force stop / Uninstall / Clear data).

## 1. Inventory (what exists today, measured by reading the tree at 653f0299)

| Piece | State | Where |
|---|---|---|
| App identity | **done.** Sticky kernel label `app:<name>` per task, set from the bundle path `/apps/<n>.osp|.prog`; SYSTEM bundles stay unlabelled (= the user). Cannot be cleared or widened. | `kernel/sched/origin.fi`, `SYS_OSUM_ORIGIN` (1990) |
| Manifest v2 (`perm=`) | **lint only.** `osdk` checks `perm=` names (`net notify clipboard.read clipboard.write fs.home audio.play`); only `net` has an effect. (r609, r646) | `tools/sdk/osdk.py`, `docs/SDK.md` |
| Network per app | **done.** `net=real|filtered|faked|none` in INFO, enforced by netview per process; derived from `perm=net` by `osdk build`. | `kernel/net/netview.fi`, `kernel/user/appdir.fi` (A_NET) |
| Network use per app | **done.** netmon books sent/received per program and period. | `kernel/net/netmon.fi`, `docs/NETMON.md` |
| Battery share per app | **done.** powermon splits the *measured* `_BST` rate by CPU ticks into 16 program rows (honest: "measured total, proportionally attributed"). | `kernel/pwr/pmon.fi`, `docs/POWERMON.md` |
| Limits | **partial.** Containers (`ctr`): memory frames, CPU share 1..100, process count, net view, own root dir. 8 containers max (r410, r746). | `kernel/sched/ctr.fi`, `kernel/user/ctr.fi` |
| Bus rights | **done.** Broker decides by client (= origin label): `settings.<area>.write`, event rights, grants with seconds/permanent, audit. | `kernel/user/orientbus.fi`, `docs/ACTION-BUS.md` |
| Microphone | **done** (stage 1): per-app right at `AUDREAD`, default deny (see section 9). Capture path, indicator and global mute exist. | `kernel/drv/snd/mic.fi`, `SYS_OSUM_AUDREAD` (1855) |
| Camera | UVC protocol lib only, no driver (r7, r809) -> right can be modelled, not tested. | `lib/uvc` |
| Location / contacts / phone | no subsystem exists. A right without a service behind it is a lie -> model the bit, ship it when the service exists. | - |
| File access | **done as opt-in** (section 8): `sandbox=files` confines an app to `/data/<name>`; `osdk build` now sets it by default (section 9). | S-010 (r47) |
| Task table | 32 slots (MAX_TASKS, r344). Container table 8. Program rows in powermon 16. All three limit an "all apps" page. | `kernel/lib/kstate.fi` |
| Pause/freeze of one process | **not verified in this inventory**; signals exist, a stop/continue state for a whole app is unproven. Must be checked in stage 5. | `kernel/sched` |
| Standby | S3 works in QEMU (K-004b/c). Per-app standby is not S3; do not mix. | `docs/STANDBY-MEHRKERN.md` |

Summary: **identity, network, network counters and battery attribution already exist.** Missing are
(1) a *kernel-enforced* grant table for the other rights, (2) file isolation, (3) energy *modes* that act, (4) the page.

## 2. Rights model

- **Declared** by the app: `perm=` in INFO (manifest v2). The ceiling: a right that is not declared can never be granted.
- **Granted** by the person: one bit per (app, right) in a kernel table, default **deny** for every gated right.
  Only an *unlabelled* process (= the person's tools: Settings, `apprights` CLI) may change the table. A labelled
  process (any app, any child of an app) gets `EPERM`, same stickiness argument as `origin.fi`.
- **Enforced** at the kernel chokepoint of each right, using the caller's label, *not* in the bus alone:
  a right that only the bus checks is bypassed by an app that skips the bus.
  Unlabelled callers (the person, system tools) are never gated (no regression for the shipped image).
- **Persisted** in `/etc/apprights.conf` (`app right[,right]` lines); loaded at login by a root helper. (stage 2)
- Rights, with the chokepoint and when it is real:

| Right | Bit | Chokepoint | Real when |
|---|---|---|---|
| `mic` | 0 | `SYS_OSUM_AUDREAD` | stage 1 (this round) |
| `camera` | 1 | UVC open | camera driver exists |
| `net` | 2 | netview (exists) | mirror: grant toggles the view real/none |
| `fs.home` | 3 | VFS open (path outside the app's data dir) | stage 3 |
| `notify` | 4 | notification post | stage 2 |
| `clipboard.read/write` | 5/6 | clip syscalls | stage 2 |
| `audio.play` | 7 | `AUDWRITE` | stage 2 |
| `location`, `contacts`, `phone` | 8..10 | none yet | when a service exists |

- Data folder: `/data/<app>/` created at install, the only writable place for the app without `fs.home`.
  Enforcement = container root per app (reuses `ctr` root + `CTRENTER`) -> needs more than 8 containers (see 5).
  "Clear data" = remove that folder; "Storage" = its size (`du`).

## 3. Energy modes per app

Modes (user choice, stored next to the rights): **Unrestricted / Optimized (default) / Restricted**.
Only mechanisms that the kernel can actually act on are offered:

| Knob | Unrestricted | Optimized | Restricted | Mechanism |
|---|---|---|---|---|
| CPU share while not in front | none | `ctr` cpu 50 | cpu 10 | existing `X_CPUSH` per container |
| Wakeups (timers) | free | coalesced to >= 1 s | >= 30 s | timer slack per label (new, kernel) |
| Pause when unused | no | after 3 days | after 10 min in background | freeze whole app (needs stop state, stage 5) |
| On pause | - | drop temp files in `/data/<app>/tmp` | + revoke runtime rights (`mic camera location`), hold notifications | rights table + notify queue |
| Network in background | free | free | `none` view while unfocused | netview switch |

"Not in front" = no window of the app is focused. The window manager knows; it must tell the kernel
(one syscall/op `app foreground = <label>`). That is a new kernel interface -> stage 4.

Battery per app: **no new measurement.** Page shows powermon's share ("34 % of a measured 6.8 W"), plus netmon bytes and
wakeups (new counter, stage 4). Never "this app draws X W".

## 4. App-info page (fUi, Settings -> Apps -> <app>)

Rows in Android order: header (name, version) / Storage (data size) + **Clear data** / Network (netmon bytes, allow/deny) /
Battery (powermon share, mode picker) / **Pause app activity when unused** (switch) / Permissions (list with allow/deny from
the table, ceiling from `perm=`) / Notifications (on/off) / Clear defaults / **Force stop** (`kill` by label) / **Uninstall** (`opk`).
Settings talks through the bus: new area `settings.apps.write` (reuses r224 rights, journal, undo). The page only reads
tables the kernel already keeps. Needs Settings-page slots (`msg.fi` SLOTS 768 full, see KNOWLEDGE).

## 5. Stages (each checkable in QEMU, each with a gate and a counter-probe)

| # | Stage | Gate | Effort |
|---|---|---|---|
| 1 | Grant table in kernel + `mic` enforcement at `AUDREAD` + CLI `apprights`. **Done this round.** | `tools/apprights` | S (done) |
| 2 | `/etc/apprights.conf` persistence + loader at login; `perm=` ceiling read from INFO (appdir A_PERM); enforce `clipboard.*`, `audio.play`, `notify`; map `net` onto netview | extend gate | M |
| 3 | Per-app data dir + `fs.home` via container root; raise MAX_CTR / MAX_TASKS (r344) | gate: app cannot open `/etc/passwd` without right | L, kernel |
| 4 | Foreground notification wm -> kernel, per-app wakeup counter, CPU share by mode | gate: counter + share measured | M, kernel |
| 5 | Freeze/unfreeze app, "pause when unused", revoke + temp cleanup, notification hold | gate: frozen app makes no progress, thaw continues | L, kernel (check stop state first) |
| 6 | App-info page in fUi + `settings.apps.*` bus area + Force stop / Uninstall / Clear data | Klick-Gate | M-L |
| 7 | Manifest enforcement r226 (store refuses packages without manifest) | store gate | S |

Rough total after stage 1: 4-6 weeks of focused work, of which stages 3 and 5 are the real kernel work.

## 6. What is NOT promised

- No per-process current measurement (impossible, see POWERMON.md).
- No hardware test: camera, location, phone have no driver/service; their bits are reserved, not enforced.
- Without file isolation (stage 3) an app can still read files directly; `mic`/`net` are real, "Storage" permission is not yet.
- Rights granted to a *service* app act for everything it forks (label is sticky) - intended.

## 7. Stage 1 as built

- `lib/apprights/policy.fi`: right names/bits, grant table (16 apps), `allows(label, bit)`. Importable from kernel and host.
- Kernel: `SYS_OSUM_ORIGIN` ops `2 = RIGHTS_SET` (unlabelled caller only) and `3 = RIGHTS_GET`; `do_audread` returns `-EACCES`
  for a labelled `app:<n>` task without `mic`.
- `/bin/apprights set|get|trymic|trygrant` (`kernel/user/apprights.fi`). Gate `tools/apprights/run.sh`.

## 7. Status AR-1b / AR-2 (15.10.2026)

- `/bin/apprights` is in the usbimg PROGS (62 KiB). `apprights load` runs at desktop start (kgui `desk_start`, right after `sntp boot`).
- **Ceiling** = `perm=` of `/apps/<n>.osp|.prog/INFO`. `load` registers it per app (ORIGIN op 4); no `perm=` line = ceiling 0;
  SYSTEM bundles (root file `SYSTEM`) are the person's own tools and get no table slot. A grant above the ceiling is refused
  (`set fail 1`, nothing changes); lowering a ceiling clamps the grants at once. Only an unlabelled caller can set a ceiling.
- **Persistence** `/etc/apprights.conf`: `<app> <right>[,<right>]`, only apps with a grant. `apprights set` rewrites it; `load`
  applies it, clamps lines above the ceiling and skips (counts) bad lines.
- **Enforced in the kernel** (label `app:<name>`, unlabelled never gated): `mic` (AUDREAD), `audio.play` (AUDWRITE),
  `clipboard.write` / `clipboard.read` / `notify` (do_bus: CLIPSET / CLIPGET / NOTIPOST), `net` (netview.view_of: no grant = view none,
  in force at the next call, revoke too). Not gated: CLIPINFO (metadata), drag-and-drop, reading notifications.
- Declared-only: `camera fs.home location contacts phone` (no service / no isolation yet).
- Gates: `apprights` (stage 1), `apprights-host` (lib + 12 mutations), `apprights2` (QEMU, restart over the same disk, ceiling, enforcement, 3 counter-probes).
- Known limits: `load` runs asynchronously after the desktop starts, an app started in the first moments runs at default deny; the conf is
  rewritten in place (no atomic rename); the table holds 16 apps.

## 8. Stage 3 as built: file sandbox (S-010, 25.10.2026)

- **Opt-in by manifest:** INFO line `sandbox=files`. `apprights load` passes it with the ceiling (ORIGIN op 4, flag bit 16384 = `policy.F_SANDBOX`, not part of `perm=`) and creates `/data/<name>`.
- **Confined** = sticky label `app:<name>` + flag + no `fs.home` grant. Granting `fs.home` lifts it at once, revoking confines again. Unlabelled callers, other labels, SYSTEM bundles, apps without the flag and apps without a table slot are never limited.
- **Rules** (`lib/apprights/fspolicy.fi`, pure): read = `/data/<name>` + `/bin/ /lib/ /usr/ /apps/ /proc/ /system/ /etc/ssl/ /etc/zoneinfo/ /etc/fonts/ /dev/shm/` + exact `/ /data /etc/resolv.conf /etc/hosts /etc/localtime /etc/locale.conf /dev/null /dev/zero /dev/urandom /dev/random /dev/tty /dev/fb`. Write = `/data/<name>` only. Symlink, hard link, chmod, chown, chroot refused.
- **Chokepoints** (`kernel/ipc/appfs.fi`): every path that goes through `perm.walk` is read-checked (open, stat, exec lookups, chdir, readlink ...); `perm.walk_w` adds the write rule for unlink, rmdir, mkdir, rename (both names), utimensat; `open_named` checks write intent (O_WRONLY/O_RDWR/O_CREAT/O_TRUNC). Paths are already absolute and `..`-folded (`uio.resolve`), so the prefix test is sound.
- **Gates:** `bash tools/apprights-host/run.sh` (host checks plus mutations incl. 11 for the sandbox), `bash tools/appfs/run.sh` (QEMU, `apprights tryfs`, counter-probes a/b/c).
- **Known limits:** `load` runs after the desktop starts, so an app started in the first moments is unconfined; no file picker portal yet (a confined app cannot open a file the person chose); the shipped packages (mail, notes, social, fvviewer, jarvismini) do not say `sandbox=files` yet; syscalls that take no path through `perm.walk` (fd-relative opens on a held directory fd, size changes by path) are not audited; /proc is fully readable.

## 9. Measured enforcement (12.12.2026, measured on main 2e775eb50 + this change)

"Enforced" = a labelled app (`app:<x>`) without the right is refused by the KERNEL, not by a library or the bus; checked in QEMU.
Unlabelled callers (the person's tools, SYSTEM bundles) are never gated; every gate has a counter-probe (a kernel built without the check must go red).

### 9.1 Rights

| Right | Chokepoint | Enforced | Gate |
|---|---|---|---|
| `mic` | `SYS_OSUM_AUDREAD` (`do_audread`) | yes | `apprights` (default deny, per app, revoke, no self-grant, counter-probe) |
| `audio.play` | `AUDOPEN/AUDWRITE`, volume of foreign slots | yes | `apprights2`, `audrights` |
| `clipboard.read` / `clipboard.write` | `do_bus` CLIPGET / CLIPSET | yes (CLIPINFO and drag-and-drop not gated) | `apprights2` |
| `notify` | `do_bus` NOTIPOST | yes (reading notifications not gated) | `apprights2` |
| `net` | `netview.view_of` (no grant = view `none`, effective at the next call) | yes | `apprights2` |
| `fs.home` | `appfs` read/write checks in the VFS entry points | yes, but only for apps with `sandbox=files` | `appfs`, `appsandbox` |
| `window.float`, `hotkey` | window server / hotkey table | yes (own gates) | `winfloat`, `winfloatlock` |
| `autostart`, `shell.contextmenu`, `tray`, `defaults` | decision in `lib/sysext` (system extensions, `docs/SYSTEM-EXTENSIONS.md`); the broker that applies them is not wired | **not yet** (bits 13..16 exist, App info shows the toggles, default deny) | `sysext-host`, `apprights-host` |
| `camera` | none (UVC protocol library, no driver) | no, bit reserved | - |
| `location`, `contacts`, `phone` | none (no service) | no, bit reserved | - |

Persistence (`/etc/apprights.conf`), manifest ceiling (`perm=`) and automatic grants for signed packages: `apprights2`, `apprights3`.

### 9.2 File sandbox: bypass matrix (`bash tools/appsandbox/run.sh`, rows in `tools/appsandbox/cases.txt`)

Confined app `box` (`sandbox=files`, no `fs.home`); one syscall per row.

| Attack | Chokepoint | Enforced |
|---|---|---|
| read `/etc`, `/home`, another app's `/data/<x>` | `perm.walk` -> `appfs.read_ok` | yes |
| `..` out of the own folder (absolute, relative after `chdir`, relative to a directory fd with `openat`) | path folded by `uio.resolve` and `fspolicy.fold` | yes |
| create / write / open with O_TRUNC outside `/data/<name>` (also inside readable `/bin`) | `open_named` write intent, `perm.walk_w` | yes |
| unlink, rmdir, mkdir, mknod (fifo), rename (both names), utimensat outside the own folder | `perm.walk_w` | yes |
| hard link, symlink, chmod, chown, chroot (even inside the own folder) | `appfs.free_ok` | yes |
| stat, lstat, readlink, chdir of a foreign path | `perm.walk` | yes |
| `access()` of a foreign path | was NOT enforced (VFS check ran first); now `appfs.read_ok` in `do_access` | yes (new) |
| exec of a program in another app's folder or `/home` | was NOT enforced (`execve` and `exec` never asked `appfs`); now checked right after the path fetch | yes (new) |
| `/proc/<pid>/...` of another party | was NOT enforced (`/proc/` fully readable); now only tasks with the same sticky label (unlabelled system tasks and absent pids answer "denied") | yes (new) |
| app that has no `sandbox=files` line | not confined (opt-in) | no, see 9.3 |

Counter-probes in the gate: (a) confinement disabled, (b) link refusal disabled, (c) per-pid `/proc` rule disabled, (d) exec check disabled; each lets the matching row through.

### 9.3 Known gaps (Roadmap)

- Confinement is opt-in per manifest. `osdk build` now writes `sandbox=files` into the bundle INFO of every new SDK app that does not declare `fs.home`; the shipped packages (mail, notes, social, fvviewer, jarvismini) still run unconfined until they are audited and a file picker portal exists.
- A symlink planted by someone else inside `/data/<name>` that points out of it is followed (the prefix test is lexical). The test image has no symlink-capable volume (`symlink` answers EPERM below OFS v3), so this is not measured.
- Fds that were opened before the label was set stay valid; `load` runs after the desktop start (first moments unconfined).
- A confined app may exec what it wrote into its own folder (no `noexec` on `/data`).
- No SELinux-style central policy, no own UID per app, no runtime permission dialog yet (rights are granted in Settings -> Apps only).
