# Drivers, native-only cleanliness, folder grants, search (addendum, 17.12.2026)

Addendum to `OS-DEEP-RESEARCH-2026-12.md` (sections 2.3, 3.2, 3.3). Read-only research, no code changed, nothing run on a device.
Tags: [measured] = command run on main 6ce275af5; [doc] = repo doc; [web/memory] = general knowledge, verify before building; [judgement] = my estimate.

## 1. Driver strategy: native core, store lookup, Linux driver as fallback

### 1.1 Boss goal in one sentence
Base image carries a few native drivers; at install the OS inventories hardware, asks the store for a native driver, and if there is none takes a Linux driver (compat/linuxkpi), GPUs included.

### 1.2 Fixed constraints
- **No stable in-kernel ABI in Linux, so `.ko` files cannot be loaded** [doc: `LINUXKPI-PLAN.md` section 1]. Every Linux driver is *recompiled from source* against our shim, per Linux version.
- **Boss rule 04.11**: compat is never in the base image, only an optional signed store download (`DRIVER-TIERS.md`). Policy file `/etc/drvstore.conf` `tiers=native+compat` decides; absent = native only.
- Shim size [doc]: ~550 shared names + ~640 per big GPU driver (measured by `compat/linuxkpi/measure.py`: bochs 515 closed, nouveau 641, xe 788, amdgpu 841, i915 918).
- Gap today [from the deep research 3.1]: i915 305/305 units compile, **1,239 undefined**; amdgpu 869/869, 953 undefined. Wi-Fi (iwlwifi AX2xx) runs on the Surface.

### 1.3 Pipeline (what exists, what is missing)
```
device (PCI/USB id) -> hwinv report -> drvcatalog match -> offer -> signed package download -> drvstore bind
                                             |  native row wins
                                             +- else compat row (tier=compat)  -> one confirmation
                                             +- else "no driver", report id (opt-in) so the server ranks it
```
| Stage | State | What to build |
|---|---|---|
| Inventory | `hwinv`, `/proc/drivers` `drv=none` [doc] | export as one text report (ids + driver state) |
| Catalog | none | `drvcatalog`, see deep research 3.3 (signed, rows `<match> <pkg> <tier> <size> <min-abi>`) |
| Match | `drvctl match` (specificity rule, `rank`) | `drvctl offer` runs it over `src=none`; **native rank beats compat** (already proven by gate `tiers`) |
| Package | `mkpkg.py`, `compat/linuxkpi/pack.sh` | **catalog row also carries `linux=<ver>` of the sources** |
| Build farm | per-driver scripts | see 1.4 |
| Install UI | none | Settings -> Devices card + first-boot screen (1.7) |

### 1.4 Build farm on OUR server (the part Linux makes unavoidable)
- Input: `compat/linuxkpi/sources.tsv` (pins version + sha256; driver code is never patched, fixes go into the shim [doc]). Today one version is pinned: 6.12.101.
- One package = `{driver .omod + shim .omod + fw by hash}` built for a *source version* V. The shim exposes the API of V; **a driver of kernel V+1 cannot run on shim V** (renamed/removed functions) [web/memory]. So the farm builds a **matrix `driver set x pinned LTS version`**; the catalog row says which. Hardware newer than the pinned LTS needs the next pinned version (new shim overlay `shim/v<ver>/`, own ratchet file in `compat/linuxkpi/units/`).
- Policy [judgement]: pin at most **two** Linux versions (current LTS + next). Every version doubles the shim test matrix; the ratchet (undefined count only moves down) is what keeps it affordable.
- Reproducible: pinned gcc + flags file, sha256 of each `.o` in `SOURCES.txt` [doc]; signed with the same Ed25519 key as `.omod`. The farm is a heavy job (`/root/jarvis/bin/heavy`), output goes to the OTA feed like `tools/drvfeed`.
- CI per package: bind on a fake device in QEMU (gate G4a style) before it enters the catalog; **a package without a green bind check is never listed**. This is also the only honest answer to "covers everything Linux supports": coverage = catalog rows with a green bind check, not the Linux driver count.

### 1.5 Shim coverage: what "roughly everything" costs
Staging by value [judgement]:
1. **Wi-Fi/Ethernet/USB class** (mac80211 on `lib/wlan`): done for iwlwifi, rtw89 builds. These are small tails; most laptops are covered by 5-8 drivers.
2. **Storage/input/audio/camera/sensors**: mostly native already (xHCI, NVMe, HDA, UVC); compat only for odd ones. Do not shim what native has.
3. **GPU**: the 550 shared names first (workqueue/time/debugfs/i2c/ACPI opregion, list in deep research 3.2), then the per-driver tail: i915 ~370 on top, amdgpu ~290, nouveau ~90 (641 direct minus shared) [derived from the table above; judgement].
4. Do NOT promise: anything needing `userptr`/HMM, `vfio`, DKMS-only vendor modules, closed `.ko`.

### 1.6 GPU specifics
**Kernel side** = DRM core compiled from the real Linux sources (S1) on the shim, plus our `gcbridge` GEM bridge (`kernel/gfx/drm/gpucore/`). **User side** = Mesa. Today Mesa 26.1.6 for musl exists on the guest, reaches `DRM_IOCTL_VIRTGPU_GET_CAPS`, `wayd` has no `zwp_linux_dmabuf_v1` [doc: `MESA-PLAN.md`]. For real GPUs Mesa needs:
- the vendor's render node with the **real Linux DRM uAPI** (`DRM_IOCTL_I915_*`/`XE_*`/`AMDGPU_*`/nouveau) - this falls out for free if the Linux driver is compiled unmodified; the uAPI numbers are the contract, so `devfs` must expose `/dev/dri/renderD*` with ioctl + mmap + dma-buf fd passing + `poll` on fences. Missing items: dma-buf export/import fds across processes, `syncobj`, `DRM_IOCTL_PRIME_*`.
- libc: Mesa is built for musl today; **glibc runtime** (`runtime-glibc-debian13`, `r1825`) is needed only for closed vendor libs (NVIDIA) and for Steam. Mesa itself can stay on musl and be shipped as a store runtime package `runtime-mesa` (anv/radv/nvk/iris). One Mesa build per Linux ABI of the driver (Mesa and kernel uAPI are decoupled by version checks, so one Mesa 26.x serves 6.12 uAPI [web/memory, verify]).
- Display handoff: `wayd` must speak `zwp_linux_dmabuf_v1` (zero-copy) or fall back to `wl_shm` (slow but works); this is independent of the driver route.

**Intel**: i915 (Gen<=12) / xe (Gen12+) kernel + Mesa iris/anv. This replaces native RCS 3D; recommendation in deep research 3.2 stands (keep native display+blit+compositor, 3D via lkpi + anv). **Boss decision still open (`r1831`)**; this addendum adds one argument: with the catalog flow, native-display + lkpi-3D are two packages, so the native display driver is the fallback when the compat package fails to bind - the "boot loop after bad driver" case is covered by `ban`.

**AMD**: amdgpu (953 undefined) + Mesa radv/radeonsi; firmware is 646 blobs (hash-bound `fw=`); biggest tail, last.

**NVIDIA** - two routes:
| | A. nouveau + GSP + NVK | B. `open-gpu-kernel-modules` + closed userspace |
|---|---|---|
| Kernel | nouveau in 6.12 [web/memory: GSP firmware path for Turing+ upstream], needs `drm_gpuvm`, `drm_sched`, ttm, firmware 431 names (measured) | NVIDIA open modules (MIT/GPL dual, Turing+; kernel interface layer + RM core in source) [web/memory, verify]; they are a big out-of-tree module that expects the full Linux API incl. `nvidia-uvm`, `nvidia-modeset`, DRM bridge |
| Userspace | Mesa NVK (Vulkan) + Zink for GL: open, musl-capable | **closed** `libnvidia-*`, `libGLX_nvidia`, CUDA: glibc-only, talk to `/dev/nvidiactl`, `/dev/nvidia0`, `/dev/nvidia-uvm` via private ioctls and mmap |
| Needs from us | shim only (same as amdgpu) | shim **plus a Linux-ABI layer in front of the closed libs** (ioctl/mmap/futex/epoll semantics of Linux, glibc runtime) |
| Redistribution | all open | closed libs: licence check needed before hosting on our store; safer = download from NVIDIA on the device at install, hash-pinned [judgement] |
| Performance/features | NVK Vulkan is young; good for desktop, reclocking depends on GSP | full vendor performance, CUDA |
Recommendation [judgement]: **A first** (one shim, one Mesa, nothing closed, same shape as amdgpu/Intel); B as an optional later package `tier=compat-closed` only when the Linux-ABI/glibc runtime is proven by Steam/Wine anyway. Do not start B before `r1825` + dmabuf work land.

### 1.7 How the auto-offer fits Boss rule 04.11
The rule forbids compat in the *base image*, not an offer. Proposal:
1. **Installer/first boot is native-only.** After the native install the first-boot screen "Hardware check" lists devices with `drv=none`; the catalog snapshot is fetched like an OTA feed (needs network).
2. **Chicken-and-egg: Wi-Fi.** If the only NIC needs a compat driver there is no network to fetch it. Options: (a) Ethernet/USB tethering (native), (b) a *separate* artifact "Osum installer + driver pack" (`DRIVER_TIERS=native+compat` build, which `tools/lib/tiers.sh` already supports; the base ISO stays Linux-free and the tier gate still proves it), (c) offline pack on a second stick partition. Choose (b)+(a). Note `tools/usbimg/build.sh` already has `COMPAT_WLAN` staging of Wi-Fi packages; that code must move behind the neutral hook from section 2.
3. **One consent dialog**: "N devices have no native driver. Linux drivers are available (compat, runs with full kernel privileges). Install?" Default off, per package, remembered in `/etc/drvstore.conf`. The consent writes `tiers=native+compat`; nothing else changes the policy.
4. Never auto-load on boot without that file; a bind that fails twice sets `ban` for the device id.
5. Gate: the base image build stays under `tools/tiers/run.sh`; the offer UI is a separate gate with a fake catalog.

### 1.8 Roadmap items (new, no overlap with r1820-r1822, r1828-r1844)
- r1845 (A): `drvcatalog` row gets `linux=<ver>` + build-farm matrix job (heavy) with bind-check gate; two pinned Linux versions policy.
- r1846 (B): first-boot "Hardware check" + consent dialog + installer variant "with driver pack" (depends on r1820).
- r1847 (C): DRM uAPI contract for real GPUs: dma-buf fd export/import, syncobj, PRIME ioctls, `zwp_linux_dmabuf_v1` in `wayd` (blocks any Mesa 3D).
- r1848 (D): store runtime `runtime-mesa` (anv/radv/nvk/iris) separate from the glibc runtime.
- r1849 (E): NVIDIA route A spike: nouveau on shim, units compile ratchet (like i915/amdgpu).

## 2. Native-only cleanliness

### 2.1 Why the gate does not catch the leaks [measured]
`tools/tiers/run.sh` scans `NATIVE_DIRS="kernel boot lib module tools/build-kernel.sh ..."` with `NEEDLE='linuxkpi|lkpi|compat/linuxkpi|vermagic=|Linux version'` using `grep -rIlE`. Three causes:
1. **Case-sensitive needle.** `LinuxKPI` (boot word text in `words_iwl.fi`) and `FAMILY_LKPI` (`gcuapi.fi`) do not match `linuxkpi|lkpi`. Lower-case hits are found by the same command **today** (`grep -rIlE` over `NATIVE_DIRS` lists gcbridge.fi, gcprobe.fi, drvhw.fi, 4 READMEs and `tools/usbimg/build.sh`), so the "native tree never references compat" check would be red if it ran.
2. **The gate is not triggered by those edits.** Its path trigger in `tools/qa/gates.tsv` (line `tiers`) is `tools/tiers/*, tools/lib/tiers.sh, compat/*, mkpkg.py, drvinf/drvstore/drvdev, drvctl, drvpkg, usbimg/build.sh`. A change in `kernel/gfx/drm/gpucore/*`, `kernel/bus/drvhw.fi` or `kernel/lib/modes/*` never selects the gate; lane is `full` + `auto`, so leaks entered through unrelated commits. (I did not run the gate itself: it is a QEMU gate; the grep part is reproduced above.)
3. **`tools/usbimg` is listed as native dir but legitimately names `compat/linuxkpi/wifipkgs.sh`** (line 643). The gate's own list contradicts it; the check can only go green by removing the reference (hook, 2.3).
Also: only `linuxkpi|lkpi` is scanned. `compat` as a word, `Linux driver`, `iwlwifi` (a Linux driver name that is also our `lkpiiwl` gate name) and `kernel/**/README.md` are policy-undefined.

### 2.2 Leak list (case-insensitive grep, main 6ce275af5)
| File | What | Kind |
|---|---|---|
| `kernel/gfx/drm/gpucore/gcbridge.fi:17,73` | comment "Kernel side of the linuxkpi GEM bridge (compat/linuxkpi/shim/src/drm_gem_bridge.c)"; uses `FAMILY_LKPI` | comment path + symbol use |
| `kernel/gfx/drm/gpucore/gcuapi.fi:8,39` | `FAMILY_LKPI = 2` exported | **symbol** (also part of the uAPI value space: the number 2 stays) |
| `kernel/gfx/drm/gpucore/gcprobe.fi:10` | comment "A linuxkpi DRM driver does not probe..." | comment |
| `kernel/gfx/drm/gpucore/README.md:9,10` | linuxkpi GEM bridge, `compat/linuxkpi/gembridge` | doc path |
| `kernel/bus/drvhw.fi:85` | comment "...can make the lkpi shim..." | comment |
| `kernel/lib/modes/words_iwl.fi:57` | boot word doc string "force LinuxKPI compatibility iwlwifi path" | **string in the kernel image** (shows in `/proc` word help) |
| `kernel/arch/x86_64/README.md:10`, `kernel/drv/net/wlan/testbed/README.md:6` (gate `lkpiiwl`), `kernel/ldr/README.md:17` (`tools/lkpi80211/ax201.sh`), `lib/wlan/README.md:18` | doc references | docs |
| `tools/usbimg/build.sh:643` | `bash compat/linuxkpi/wifipkgs.sh ...` | **path** in a native build script |
Outside the scanned dirs but related: `tools/lkpi*`, `tools/drm/{lkpi,gcbridge,gembridge}.sh`, `tools/qa/gates.tsv` (16 rows) and `licenses/registry.txt` mention it; per the rule "all compat gates live under `compat/<name>/`" they belong in `compat/linuxkpi/tools/` (the tiers doc forbids `tools/linuxkpi` only by name, so `tools/lkpi*` slipped through; the gate checks `[ ! -e tools/linuxkpi ]` only).

### 2.3 Fix proposal (small, in this order)
1. `gcuapi.FAMILY_LKPI` -> **`FAMILY_EXTERNAL`** (value 2 unchanged; meaning: "backend registered by a loadable module through the bridge"). Update `gcbridge.fi:73`. Same for the boot word text: "force the external-driver Wi-Fi path" or drop the product name; keep the word number.
2. Comments: say "loadable DRM driver module" / "external driver shim", no product, no path. READMEs: move the compat gate names into `compat/linuxkpi/README.md` (one place that lists which native seams it uses).
3. `tools/usbimg/build.sh`: replace the direct call with the neutral hook that `tiers.sh` already provides (`tiers_stage_args`): `COMPAT_PACKAGES` dir staged by `tools/lib/tiers.sh`; Wi-Fi package building (`wifipkgs.sh`) is invoked by the *caller* (a `compat/linuxkpi/` script) before the image build. Then `tools/usbimg` is truly native.
4. Move `tools/lkpi80211`, `tools/lkpidrm`, `tools/lkpipci`, `tools/drm/{lkpi,gcbridge,gembridge}.sh` to `compat/linuxkpi/gates/` and update `tools/qa/gates.tsv` globs (about 30 file moves, mechanical; the tiers gate then also checks `tools/` for `lkpi*` names).
5. **Gate repair**: (a) `grep -i`, needle `linuxkpi|lkpi|vermagic=|Linux version|compat/` limited to `.fi .md .sh .c .h` and READMEs; (b) add `kernel/** lib/** boot/** module/**` to the `tiers` path trigger **or** make the grep part a *quick-lane* gate of its own (`tiersleak`, host-only, 1 s) so QEMU is not needed; (c) counter-proofs for upper-case and README leaks; (d) scan the built kernel image for the strings `LinuxKPI`/`lkpi` (the existing image scan is case-sensitive too: switch to `grep -ai`).
6. Allowed-list: the vendor-neutral hooks of DRIVER-TIERS section 2 (`tier=`, `requires=`, `tiers=` policy) must not be flagged: none of them contain the needle words, fine.

### 2.4 Roadmap items
- r1850 (F): tiers leak fix (steps 1-4) + `tiersleak` quick gate (5). Effort S-M, risk low (gcuapi value unchanged).

## 3. Steam / game libraries vs the file sandbox: per-folder grants

### 3.1 Today [doc/measured]
Confined app (`sandbox=files`, no `fs.home`): read = `/data/<name>` + system prefixes, write = `/data/<name>` only; all-or-nothing `fs.home` lifts it completely (`lib/apprights/fspolicy.fi`, `APP-RECHTE-ENERGIE.md` section 8). Policy is pure prefix tests on `..`-folded absolute paths; links and chmod refused. No picker, so a confined app cannot open a person-chosen file. 0 of 15 shipped packages declare `sandbox=files`.

### 3.2 Generic mechanism: path grants
One new right kind in the existing table: **`fs.path` grants = rows `{app, path, mode r|rw, source, expires}`**, evaluated in `fspolicy` *in addition* to the fixed prefixes. Nothing else in the kernel changes: `perm.walk`/`walk_w` already call `read_ok`/`write_ok`; they gain one more `tbl_match` over the app's grant rows (same prefix function, same fold).
- Persistence: `/etc/appgrants.conf` next to `/etc/apprights.conf` (`app path mode source`), written only by an unlabelled process (Settings, the portal service) - same rule as the rights table [doc: "only an unlabelled process may change the table"].
- Scope: a grant covers the folder **and below**, never above. The match is on the folded path; **the grant also stores the device/volume id of the folder** (like Android SAF persistable URIs remember the tree); if a different drive is mounted at the same path the grant does not apply. This is what makes "other drive" grants safe on unplug/replug.
- **Symlinks/links**: the sandbox refuses creating links already; reading *through* an existing link out of the granted tree must resolve before the prefix test (resolved path is what is compared - `uio.resolve` folds `..` only, so resolution of symlinks inside granted trees needs checking: [verify] `perm.walk` order).
- Revocation: Settings -> Apps -> `<app>` -> Files lists grants with Remove; kernel row cleared at once (same as `fs.home` revoke).
- Hard limits (never grantable): `/etc`, `/apps`, `/system`, `/proc`, `/dev`, other apps' `/data/<x>`, the root of a volume if it contains `/apps` (system volume). Home-wide grant stays the existing `fs.home`.
- **Ceiling in the manifest** (like `perm=`): INFO `fs.paths=picker` (can ask), `fs.paths=none`. A package without the ceiling can never receive grants.

### 3.3 Picker portal (confined apps get a person-chosen path)
```
app -> portal request (bus, attested caller = app:<name>) { op: open|save|folder, filters, mode }
portal service (unconfined, system) -> dialogd shows the picker over the app window, title shows the app name
person picks file/folder -> portal:
    file   : one-shot grant row {path, mode, source=picker, expires=app exit or 24 h} + returns an fd (SCM_RIGHTS over the existing Unix socket)
    folder : persistent grant row (if the app ceiling allows) + returns the path
app opens the path normally; appfs finds the grant row
```
- The picker runs **outside** the sandbox; the app cannot spoof clicks because the dialog is a system window (`dialogd`) and the caller identity is attested by the bus (`AB-003` [doc]). The app only learns what the person chose.
- fd handoff is the strongest form (no path rights at all); needed for one-off "Open file". Folder grants are what Steam/Wine need.
- "Save as": picker returns an fd opened with `O_CREAT` by the portal; the app never writes outside.
- Recent files: per-app list kept by the portal (paths + grant rows), shown in the picker.
- **One mechanism, three entry points**: (1) picker (interactive), (2) Settings -> Apps -> Files "Add folder" (same grant row, `source=settings`), (3) install-time manifest `fs.paths.default=` for non-sensitive standard folders (`Downloads`, never `Documents` without prompt). All write the same table. This also serves the file-open association: double-click in Explorer passes the file as a one-shot grant to the opened app.
- Known gap [doc]: "fds opened before the label was set stay valid" is a bug for sandbox, a feature for the portal.

### 3.4 Steam and other game libraries
Steam (Linux build) runs on the glibc runtime (`runtime-glibc-debian13`, `r1825`) inside the Linux ABI layer; its library = `steamapps/` folders on any drive (`libraryfolders.vdf`). Flow:
1. Install gives Steam `sandbox=files`, grant `/data/steam` (client, cache, default library).
2. First start: Steam asks the portal "Add library folder" -> person picks `D:\Games`/`/mnt/ssd2/SteamLibrary` -> persistent `rw` grant with volume id. A second drive = a second grant; Steam's own library dialog uses the portal because the Linux side sees the granted path (the Linux ABI layer maps our path 1:1; no FUSE needed).
3. Games are child processes of Steam, they inherit the label `app:steam` (sticky label by bundle path [doc]) - so they get the same grants. A game cannot reach `/data/<other>` or the home folder; saves live under `steamapps/compatdata/<id>/pfx` (Wine prefix) inside the granted library or `/data/steam`.
4. Controller/GPU/network rights are separate rights (`net`, device nodes) - the game library problem is *only* the path grant. Per-game rights come later; not needed for the first step.
5. Edge cases: library on a removable disk (grant dormant until volume id returns), exFAT/NTFS drives (case/permission model; grant works on the path, not on ownership), a path with spaces/unicode (grant is stored as folded absolute path; test).
6. Same machinery for Lutris/Bottles-like launchers, photo apps (a "Pictures" folder grant), editors (project folder), backup tools. No Steam-specific code in the kernel; only a Steam *package recipe*.

### 3.5 Roadmap items (extend `r1633`, do not duplicate it)
- r1851 (G): `fs.path` grant table + `fspolicy` extension + volume id + Settings list; gate extends `tools/appfs` with counter-probes: grant works, sibling denied, `..`/symlink escape denied, other-volume-at-same-path denied, revoked row stops access.
- r1852 (H): portal service (bus op `portal.open|save|folder`) + `dialogd` picker + fd handoff; depends on r1851 (NEW-G), builds part 2 of `r1633`.
- r1853 (I): Steam recipe spike: glibc runtime + library folder grant, no kernel code; depends on `r1825`, r1851 (NEW-G)/H.

## 4. Search: how the start-search worker compares

### 4.1 Reference models
| System | Model | Strength | Weakness |
|---|---|---|---|
| **GNOME SearchProvider2** [web/memory] | D-Bus: `GetInitialResultSet(terms)`, `GetSubsearchResultSet`, `GetResultMetas(ids)`, `ActivateResult`, `LaunchSearch`; provider declared in a `.ini` (`DesktopId`, `BusName`, `ObjectPath`); the shell calls all providers in parallel and merges | out-of-process, any language, app-owned results, async | many D-Bus round trips, shell cannot rank across providers, apps must be running or activatable |
| **KDE KRunner** [web/memory] | plugins (in-process, later D-Bus runners) return `QueryMatch` with relevance; per-runner timeout; KRunner sorts | rich actions on a match, relevance score from the provider | in-process plugin crashes the shell (hence D-Bus runner), scores are not comparable across runners |
| **Windows Search** [web/memory] | system indexer service + property handlers/IFilters ("importers" per file type) + protocol handlers; queried via AQS | fast (pre-built index), content search | heavy indexer, privacy surface, apps do not answer live |
| **Spotlight** [web/memory] | system index (`mds`) + per-type **importers** (Spotlight plugins; apps donate `CSSearchableItem`s) | apps donate data, no live query needed | black box; donated data can go stale |
| **Android AppSearch** [web/memory] | apps push documents into a system index (schema + sessions) | simple, per-app isolated | no live-only sources |

Three models: **live query** (GNOME, KRunner), **system index** (Windows, Spotlight, files), **app-donated index** (Spotlight CSSearchableItem, AppSearch). A good design supports all three behind one result row type.

### 4.2 The worker's design (as visible in its worktree `s_mxrasuxut9je`, uncommitted; read-only look)
Note: the order said "bus-based provider protocol"; what I see is **in-process**:
- `lib/startsearch/provider.fi`: `struct Provider { cats, query(term,max)->n, ref_at, key_at, title, subtitle, icon, open }` - function pointers; "adding a source = one new `Provider` value in the launcher's registry".
- `kernel/user/launcher/lnprov.fi`: the registry, 7 providers (`pvcalc`, `pvapps`, `pvcmd`, `pvsettings`, `pvinapp`, `pvstore`, `pvfiles`), registration order = tie order; `lib/startsearch/{merge,rowkey,indexline,calc}.fi` merge and rank; one result list capped at 64 rows.
- **Out-of-process path today = app-declared indexes**, not live queries: INFO `search=pages|files|index:<absolute path>`; `lnsrcdecl.fi` parses it, `indexline.fi` defines the line format of an app's own index file. This is the *app-donated index* model (Spotlight/AppSearch style); a source switches off when its app is uninstalled.
- Learning/ranking (`startlearn`, `startrank`, fold/typo in `lib/search`) is shared, which is good: ranking across providers is consistent (KRunner's weakness avoided).

### 4.3 Review
Good: pure-function provider struct, single registry, one merger, no per-source special cases, app-declared index files need no running app and no IPC.
Gaps for generality (do not rebuild; ask the worker to add or file items):
1. **No live out-of-process provider.** Apps that cannot pre-index (mail server search, calendar, contacts, Jarvis, web suggestions) have no path. Add *one* more provider `pvbus` that talks to apps over the action bus (`docs/ACTION-BUS.md`, attested caller identity) with the GNOME SearchProvider2 shape: `search.query{terms, max} -> [{id, title, subtitle, icon, key}]`, `search.activate{id}`; async with a **per-provider timeout (e.g. 150 ms)** and results streamed into the list as they arrive (KRunner timeout idea). Declared in INFO `search=bus:<service>`; consent via the existing right table (a new right `search.provide`).
2. **Providers are linked into the launcher** (`import launcher.pv*`). Fine for built-ins; third-party code must go through 1 or the index files. Keep that line: *built-in = in-process, third-party = index file or bus*, never a loadable plugin in the shell (KRunner's lesson).
3. **Privacy/sandbox**: `pvfiles` indexes file names; with sandboxed apps (section 3) a donated index file lives in `/data/<name>/` and results `open` through the app (activation = bus message), so no path grant is needed. Do not let the launcher open an app's private file by path.
4. **Result row contract is the stable API**: `{title, subtitle, icon, key, activate}`; rank key defined in `rowkey.fi`. Document it in `lib/startsearch/README.md` (one page) so docs and bus provider use the same names. Check that `key` of third-party rows cannot outrank the built-ins (cap by kind: a 3rd-party base weight).
5. Content search (Windows IFilters) = future `pvindex` fed by importers per file type; the **file-type registry** (`lib/filetype/`, in the file-type worker's branch) is the natural place to name the importer per kind. Not for now.
6. Cross-check with `r41` ("one search service", deep research item 29): the worker's registry is the *client-side* merge. Whether the same engine also serves Settings search, Explorer search and the Jarvis command box is the open design question: put provider registry + merger in `lib/startsearch` (already pure/importable) and let each UI own only its provider list. Do not create a second engine.

### 4.4 Roadmap items
- r1854 (J): `pvbus` live provider (SearchProvider2-shaped over the action bus, timeout + async rows, `search.provide` right). Owner: the start-search worker after its first landing; I add the item, I do not implement it.
- r1855 (K): `lib/startsearch/README.md` row contract + rank caps for third-party rows; unit probe "3rd party cannot outrank apps".

## 5. Summary table of new roadmap items
| ID | Topic | Depends on |
|---|---|---|
| r1845 (NEW-A) | catalog `linux=` + build-farm matrix + bind-check gate | r1820 |
| r1846 (NEW-B) | first-boot hardware check, consent, installer with driver pack | r1820, r1845 (NEW-A) |
| r1847 (NEW-C) | DRM uAPI for real GPUs: dma-buf fds, syncobj, PRIME, `zwp_linux_dmabuf_v1` | r1831 decision |
| r1848 (NEW-D) | `runtime-mesa` store runtime | r1847 (NEW-C) |
| r1849 (NEW-E) | NVIDIA route A spike (nouveau on shim) | shim time/workqueue (r1707) |
| r1850 (NEW-F) | tiers leak fix + `tiersleak` gate | none |
| r1851 (NEW-G) | `fs.path` grants | r1633 |
| r1852 (NEW-H) | portal service + picker | r1851 (NEW-G) |
| r1853 (NEW-I) | Steam recipe spike | r1825, r1851 (NEW-G)/H |
| r1854 (NEW-J) | `pvbus` live search provider | start-search worker, action bus |
| r1855 (NEW-K) | search row contract README + rank caps | none |

## 6. Limits
- No gate, QEMU or device run; the leak list is a `git grep`/`grep` result on main 6ce275af5, the gate's QEMU part was not executed.
- The search worker's code is uncommitted in its worktree and may change; section 4.2 describes what I read at 17.12. (`provider.fi`, `lnprov.fi`, `lnsrcdecl.fi`).
- [web/memory] claims (GNOME/KDE/Windows/Spotlight APIs, NVIDIA module scope/licences, Mesa-uAPI version coupling) were not re-fetched; verify before building.
