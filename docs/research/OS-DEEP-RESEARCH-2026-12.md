# OrientOS deep research, December 2026

Read-only research on `origin/main` 9746c8887 (17.12.2026). No code was changed. It builds on
`docs/AUDIT-2026-12.md` (code architecture, 20 problems, already on the roadmap as `AUDIT-1..20`) and does not repeat
it; section 1.1 only shows how the audit numbers moved.

Evidence tags: **[measured]** = command run on this tree today, **[doc]** = repo document (may be stale, drift is called out),
**[web]** = external source (links in section 7), **[judgement]** = my estimate.
Effort: S = days, M = 1-3 weeks, L = more. Roadmap ids (`r1633`) point to items that already exist.

## 0. Summary

1. The repo is big and mostly consistent: 10,187 tracked files, 3,461 `.fi` files, 873,171 `.fi` lines (kernel 669k, lib 144k, tools 46k).
2. Structure debt is concentrated: `kernel/user` holds 47.5 % of all kernel-tree lines in 1,221 files, 620 of them flat in one directory.
3. The audit ratchet drifted up on 8 of 12 compared metrics since 03.12. (files > 400 lines 225 -> 242, test modules 27 -> 33, kernel-UI lines +983), while ad-hoc boot-word switches fell 690 -> 227.
4. The test infrastructure is 955 gates (`tools/qa/gates.tsv`), 322 hand-registered, 916 entries in `tools/`: the gate set is itself a maintenance problem.
5. The "English only" gate reports 0 German, but a 9-word probe still finds German comments/log text in 21 `.fi` files, 183 script files and German top-level directory names (`pruef`, `belege`, `pakete`).
6. App model: rights, identity, per-app network and a real file sandbox exist and are gate-proven, but **no shipped package turns the sandbox on** (0 of 15 `pakete/*/INFO`); there is no file picker, no data lifecycle on uninstall, no shortcut type.
7. Foreign apps: one install path is designed (`docs/FOREIGN-APPS.md`), host side done; the runtimes (glibc, wine) and the on-device dialog are the blockers, not the converters.
8. Drivers: the LinuxKPI shim is far beyond what `docs/LINUXKPI-PLAN.md` says (17,023 shim lines; i915 305/305 and amdgpu 869/869 units compile); the real gap is the link closure (i915 1,239 / amdgpu 953 undefined) and a strategy tension with the native Intel GPU work.
9. Desktop: the Win11 parity doc is from 23.10. and out of date; the biggest user-visible holes are shortcuts, notification actions/DND, a global shortcut set, uninstall cleanliness.
10. Kernel: every hardware driver is ring 0, 324 files sit in one import cycle, no ASLR was found, SMEP/SMAP + seccomp + signed modules exist; performance is at Linux parity for most syscalls and 3.5-7x slower for file metadata and large writes.

## 1. Repo structure and cleanliness

### 1.1 Numbers [measured]

Commands: `git ls-files | ...`, `wc -l`, `python3 -I tools/audit/metrics.py`, `tools/qa/gates.tsv`.

| What | Value |
|---|---|
| Tracked files | 10,187 (tools 4,230, kernel 2,576, docs 766, lib 681, pruef 600, compat 457, assets 451, belege 143, pakete 62, boot 50) |
| `.fi` files / lines | 3,461 / 873,171 (kernel 669,482; lib 144,079; tools 46,009; boot 5,675; tests 4,114; module 3,782) |
| `.fi` files > 400 / > 1,000 / > 2,000 lines | 552 / 133 / 20 (largest `kernel/app/wasm.fi` 2,846, `kernel/ui/tile.fi` 2,596, `kernel/drv/usb/xhci.fi` 2,543) |
| Tools by language | 1,633 `.sh`, 1,091 `.py`, 239 `.fi`, 226 `.c`, 176 `.md` |
| READMEs in the tree | 308 (kernel 98, lib 18); audit metric "source dirs without README": 113 (was 153) |
| Root files | 14 (clean; the `layers` gate keeps it so) |

Lines of `.fi` per kernel directory: `kernel/user` 318,194 (1,221 files), `kernel/drv` 69,717 (267), `kernel/fs` 37,241, `kernel/ui` 34,842,
`kernel/sys` 34,060, `kernel/app` 24,459, `kernel/gfx` 21,280, `kernel/sched` 16,127, `kernel/net` 15,997.
Flat directories (files directly in the dir): `kernel/user` 620, `kernel/fs` 77, `kernel/sys` 58, `kernel/net` 48, `kernel/sched` 34.
`kernel/drv` has 0 flat files (everything is in subfolders) and is the model to copy.

Audit ratchet today vs `tools/audit/baseline.json` (the audit's 03.12. state):

| Metric | Baseline | Now | Direction |
|---|---|---|---|
| kernel image files | - | 1,358 (audit text: 950) | grew |
| kernel image files > 400 lines | 225 | 242 | worse |
| test/probe modules in product kernel | 27 | 33 | worse |
| kernel UI lines (`kernel/ui`) | 33,776 | 34,759 | worse |
| settings paths in >= 3 files | 23 | 26 | worse |
| helper copies in kernel image | 52 | 54 | worse |
| boot words total | 706 | 725 | worse |
| files > 400 lines (whole tree) | 492 | 524 | worse |
| boot words not in the registry | 690 | 227 | **better** |
| dup clusters (image / tree) | 63 / 184 | 58 / 181 | better |
| dup lines (tree) | 2,378 | 2,364 | better |
| dirs without README | 153 | 113 | better |

Reading: cleanup work is landing (registry, READMEs, duplicates), but feature code (GPU compositor, Wi-Fi, Surface bring-up) adds
faster than the ratchet is lowered; the `audit` gate is red on main (known, `KNOWLEDGE.md`) and nobody owns re-baselining.

### 1.2 Findings

1. **`kernel/user` is a second repo inside `kernel/`** (1,221 files, 318k lines, 620 flat). Audit item 13 moves it to `userland/`;
   before the move it needs internal structure, otherwise the move relocates a flat directory. Largest app folders: `settings` 91 files,
   `taskbar` 36, `fuiscene` 30, `wayd` 25, `store` 20. Most of the 617 flat `.fi` files follow "facade `<app>.fi` + folder `<app>/`"
   (`launcher.fi` + `launcher/`, `deskicons.fi` + `deskicons/`); grouping by prefix is mechanical with the existing rename tooling (`tools/english/modrename.py` pattern).
2. **Gate sprawl** [measured, `tools/qa/gates.tsv`]: 955 gates; tier full 711 / nightly 61 / quick 183; needs qemu 765 (+30 with netlock), host 44, none 114;
   source auto 633 / manual 322. 916 top-level entries in `tools/`, 31 of them numbered variants (`explorer2/3/4`, `apprights2/3`, `k11..k18`, `bridge2`, `gpu3`, `s3`, `ofs3`, `metal2`, ...).
   `tools/qa/expected-red.txt` has 113 lines of known-red checks. Consequences: a full run does not fit one heavy slot (180 min limit),
   "red on old main" must be re-proved on every change, and gates with broad `paths` globs (`a11y` matches `kernel/ui/*`, `kernel/gfx/*`, `lib/fui/*`, ...) fire on almost every UI change.
3. **Docs sprawl**: 360 top-level markdown files in `docs/`; 121 are historical round logs (`ROUND*`, `RUNDE-*`: 48,465 lines), 132 have German names,
   225 of the 360 contain German words (probe `nicht|werden|Datei|Fenster|wurde`). Drift examples [measured by reading]:
   `docs/LINUXKPI-PLAN.md` section 9 says "shim build not started" (reality: `compat/linuxkpi/shim` 379 files / 17,023 lines, `build.sh`, gates `lkpidrm`, `gembridge`, `drmlib`);
   `docs/DRIVER-TIERS.md` section 6 says "no `build.sh` yet" (it exists); `docs/GPU-PLAN.md` says shim 153 files / 9,916 lines;
   `docs/WIN11-PARITAET.md` is dated 23.10. and half its rows say "assumed"; `docs/speed-osum-vs-linux-analysis.md` (11.11.) reports 480x gaps that
   the current matrix (`speed-osum-vs-linux.md`) no longer shows.
4. **German left although the gate reports 0** (`tools/english/count.py`). Probe `grep -rIil` over `kernel lib boot module tests` for
   `gesperrt|wechselbar|raeumt|abbruch|schreibmarke|ergebnis|pruefe|gestartet|geoeffnet`: 21 files. Concrete lines: `kernel/uprog/upbench.fi:1173`
   (`"abbruch-raeumt-nicht"`), `:1997` (`// 1. Ein Fenster.`), `kernel/gfx/fb/fbbase.fi:28` (`// Schreibmarke, Zeile`), `kernel/user/expdlg.fi:405`,
   `kernel/user/init.fi:81`, `kernel/user/fas/fasenc.fi:102`, `kernel/user/fas/fascmd.fi:340`. Scripts: 183 `.sh`/`.py` files in `tools/` contain German words
   (e.g. `tools/sync/schnueffel.py`). Names: tool dirs `alltag anmeldung bild fremdfs geraetekey melder netzplus netzui platte unterbau`; top-level `pruef/`, `belege/`,
   `pakete/*/rezept`, `pakete/bauen.sh`. The gate scans `.fi` identifiers/comments/log text through a dictionary; it does not scan shell/Python comments or path names.
   UI strings are exempt (i18n) and not counted.
5. **`pruef/` (600 files, 22 MB) and `belege/` (143 files, 8 MB)** are screenshots, probe scripts and evidence logs (`pruef/`: 224 png, 167 txt, 57 py): neither code nor documentation.
   They belong next to the gate that owns them or in an artifact store, not in the repo root.
6. **Dead code**: not measured (no reachability tool exists for Firn). Cheap proxy to build from `tools/layers/graph.py`: a Firn module that no gate, no `import` and no `/bin` program references.
   Likely places: the 33 test modules and the 239 `.fi` files under `tools/`.
7. **Positive**: no loose root files, `layers` gate (0 upward imports), `tools/audit` ratchet, `limits` gate and `tools/english` gate exist and are cheap; the proposals below reuse them.

### 1.3 Proposals

- Group the `kernel/user` flat files into app folders by prefix (prep for AUDIT-13), 2-3 PRs; gates `layers`, `k15`.
- Gate registry diet: merge numbered variants, retire counter-proof gates that were green > 30 days, per-gate wall-time budget in `timelimits.tsv`, an "owner area" column; target 955 -> ~600 and a quick tier under 60 minutes.
- `docs/archive/` for round logs + a header rule "Status as of <commit>" checked by a small script; fix the four stale docs named above.
- Extend the English gate to shell/Python comments and path names; rename `pruef`, `belege`, `pakete/*/rezept`, `bauen.sh` (update the gate `paths` column in the same change).
- Re-baseline policy for `audit`: explicit budget per area (feature code may grow inside a named budget), otherwise the gate stays red and is ignored.

## 2. App model vs Android / iOS / Flatpak / MSIX

### 2.1 What exists [measured/doc]

| Piece | State | Evidence |
|---|---|---|
| Package | signed `.opk` (`/apps/<n>.osp`), recipes in `pakete/<n>/{INFO,rezept,symbol.osym}`; 15 packages | `docs/packages.md`, `pakete/` |
| Identity | sticky kernel label `app:<name>` from the bundle path | `kernel/sched/origin.fi` |
| Rights | table per (app, right), ceiling from `perm=`, persisted `/etc/apprights.conf`; kernel-enforced: `mic`, `audio.play`, `clipboard.*`, `notify`, `net`, `window.float`, `hotkey`, `fs.home` | `docs/APP-RECHTE-ENERGIE.md` section 9 |
| Not enforced | `camera`, `location`, `contacts`, `phone` (bit reserved, no service) | same |
| File sandbox (S-010) | `sandbox=files` confines to `/data/<name>`, bypass matrix (link, `..`, exec, `/proc/<pid>`), gates `appfs`, `appsandbox` | `kernel/ipc/appfs.fi`, `lib/apprights/fspolicy.fi` |
| Per-app network + counters | netview per process, netmon bytes, powermon share | `kernel/net/netview.fi` |
| Updates | store apps by `stored`; system apps by the `sysapp` channel with ABI number, probe, rollback | `docs/APP-UPDATES.md` |
| Foreign apps | `.deb`/AppImage -> local package, runtime registry; host gate green; nothing run on a device | `docs/FOREIGN-APPS.md`, `tools/foreignapps` |
| Wine | E2 Notepad green but 3 of 12 runs abort (`set_queue_bits` assert), prefix start 40 s, 32-bit blocked | `docs/WINE-FEASIBILITY.md` |

### 2.2 Gaps against the reference models

| Topic | Android | Flatpak | MSIX | OrientOS today | Gap |
|---|---|---|---|---|---|
| Sandbox default | on for all apps | on, per-app overrides | on (container / virtualization) [web] | **opt-in**; 0 of 15 shipped packages declare `sandbox=files` [measured: no `sandbox=` in `pakete/*/INFO`]; the SDK sets it for new apps only | default-on is a manifest/packaging step plus a picker |
| User-chosen file access | Storage Access Framework / photo picker | FileChooser portal + document portal (FUSE view) [web] | broker + pickers | none: a confined app cannot open a file the person chose (`APP-RECHTE-ENERGIE.md` section 8) | **the** blocker for default-on |
| Runtime prompts | ask at first use | portal dialogs | capability declaration + prompts | rights granted only in Settings -> Apps | ask-on-first-use for gated rights |
| Per-app data | `/data/data/<pkg>`, wiped on uninstall | `~/.var/app/<id>` | per-package virtualized AppData, removed on uninstall [web] | `/data/<name>` exists for sandboxed apps; no lifecycle | create at install, "Clear data", uninstall asks keep/delete |
| Uninstall cleanliness | package manager owns all files | `flatpak uninstall --delete-data` | clean (virtualized writes removed, unvirtualized survive) [web] | `lx.files` list for Linux apps; no gate proves "nothing left" in `/etc`, handlers, autostart, tray, desktop | cleanliness gate |
| Shared runtimes | system libs | runtimes (org.gnome.Platform) | framework packages | `runtimes.tsv` planned (`runtime-glibc-debian13`, `runtime-wine`); only Alpine/musl `linuxrt` exists | build the glibc runtime first |
| Updates for side-loaded | store only | repo remotes | App Installer files | foreign apps: none ("re-open a newer file" planned) | feed URL in `origin.meta` later |
| Per-app energy | Doze, standby buckets | none | background tasks | designed (3 modes), stages 4-5 not built | low priority |

Size note [measured from `docs/packages.md`]: base image 39,119 KiB, packages 15,958 KiB, and each fUi program is ~1 MB (`settings` 1,564, `taskbar` 1,472, `explorer` 1,373, ten more near 1,000 KiB).
Programs are linked statically against their own copy of the UI runtime, so installed size, `sysapp` update size and RAM grow with every app. A shared fUi runtime would cut this but needs
a measurement first: how much of each 1 MB is the common runtime [judgement: most of it], and whether the dynamic loader (`docs/RUNDE-DYNLADER.md`) can serve Firn programs.

### 2.3 Concrete proposals

1. **Sandbox default-on in two steps** (extends `r1633`): (a) `osdk`/`opk` refuse a package without an explicit `sandbox=` line (`files`, or `none` with a reason that appears in the install dialog and needs the `fs.home` ceiling);
   (b) audit the shipped apps in a "log, don't deny" mode (violations printed to serial) so the path list comes from measurement, then flip each one. Order: `notes`, `mail`, `fvviewer`, `social`, `jarvismini`.
2. **File-picker portal** (Flatpak document-portal idea without FUSE): the picker is a system window (`dialogd` exists) that runs unconfined; the app receives an fd (SCM_RIGHTS over the existing Unix socket)
   or a one-time grant `{path, mode, expires}` in the table `appfs` already keeps. Today "fds opened before the label was set stay valid" is a known gap; for the portal it becomes the feature. Save-as works the same way. Recent files = a per-app list in the broker.
3. **Per-app `/data` lifecycle**: `opk install` creates `/data/<app>` (+ `cache/`, `tmp/` with different clear semantics, like Android's cache vs data); `opk remove` asks "keep my data?";
   Settings app-info shows size and "Clear data" (`APP-RECHTE` stage 6). User documents live outside `/data/<app>` and are never touched.
4. **Shared runtimes**: `runtime-glibc-debian13` first (unblocks `.deb` and AppImage, `r1825`), then `runtime-wine` (`r1827`). Both are normal packages with `kind=runtime`; apps depend through `deps=`; one copy on disk; `runtimes.tsv` is the registry.
5. **`.exe`/`.msi`/`.msix` through Wine, one prefix per app**: keep the prefix under `/data/<app>/prefix` so "Clear data" and uninstall semantics come for free (the MSIX property "removed with the app").
   `.msi`: `wine msiexec /i <file>` inside a *fresh* prefix, then read the uninstall registry keys and the Start-menu `.lnk` files the installer created to generate the package metadata (name, icon, launcher);
   `.msix` is a zip with `AppxManifest.xml`: map `Executable`/`Applications` to the launcher. Caveat [web]: Wine is not a sandbox (`Z:` maps the whole root regardless of prefix), so on Osum the file sandbox must
   confine the Wine process and the `Z:` drive may show only `/data/<app>` plus picker grants. Prefix creation is 40 s today: ship a prefilled template per Wine version (`winerun.sh` already copies one) and keep the mtime-stamp fix (`r859`).
6. **Uninstall cleanliness gate** (QEMU): snapshot `/apps /data /etc /home/*/.config /lib/drivers`, install a package that uses every integration (start-menu pin, handlers, autostart, tray, notifications, shortcut, rights), uninstall, the diff must be empty except an allow-list.
   Cheapest way to make cleanliness a property instead of a hope.
7. **Ask-on-first-use** for `mic`, `camera`, `location`, `notify`, `fs.home`: one dialog through `dialogd`, result written to the same rights table; Settings -> Apps stays the place to revoke; `perm=` is the ceiling (exists).
8. **Foreign app trust**: keep the three stages of `FOREIGN-APPS.md`; add "`sandbox=files` is forced for `trust=unsigned`" (a converted `.deb` cannot ask for `none`).

## 3. Drivers

### 3.1 State [measured unless tagged]

- Hardware drivers run in ring 0: `kernel/drv` is 69,717 lines in 267 files; `docs/DRIVER-ARCHITECTURE.md` D7: ring-3 drivers only after an IOMMU works
  (`kernel/acpi/dmar.fi`, `kernel/mm/dma.fi`, `words_iommu.fi` exist; isolation of store drivers is `r476`).
- Driver store: `kernel/bus/drvstore.fi` + `drvinf.fi`, signed `driver.inf` with `match pci|pciclass|usb|acpi`, specificity rule, `rank`, `rights=` (parsed, **not enforced**, `DRIVER-STORE.md` section 4),
  `tier=native|compat`, `drvctl list|match|install|remove|ban`; `/proc/drivers` shows `drv=<name> src=builtin|store|none` per device.
- LinuxKPI (`compat/linuxkpi`): shim 379 files / 17,023 lines (the directory holds 319 `.h` and 81 `.c`). Wi-Fi: iwlwifi AX200/201/210/211 runs on the Surface (bound and online 09.12.), rtw89 builds;
  open bugs `r1804/r1805/r1806` (shim clock fixed, FW restart unproven, global drvfw context). DRM: bochs KMS (S0), GEM bridge (`drm_gem_bridge.c`), gate `drmlib` runs unmodified `drm_mm`, `dma-fence`, `dma-resv`,
  `drm_exec`, `buddy`, `xarray` of the pinned 6.12.101 tree on the shim in a host binary.
- Ladders (`compat/linuxkpi/units/*.ratchet`, `docs/GPU-PLAN.md` section 5): **i915 305/305 units compile, 1,239 undefined; amdgpu 869/869, 953 undefined**; `r1707` amdgpu Renoir probe goal 287 -> 0 with 42 left (workqueue/time).
- Mesa: the guest has Mesa 26.1.6 for musl (`libgallium`, EGL, GBM); the probe against our render node reaches `DRM_IOCTL_VIRTGPU_GET_CAPS` and gets ENOTTY; no vendor 3D uAPI; `wayd` has `wl_shm` only (no `zwp_linux_dmabuf_v1`) [doc: `docs/MESA-PLAN.md`, 30.11.].
- Native Intel GPU: Gen12 display flip, copy-engine blit and compositor are device-proven (`r1810`); RCS E4b green, E4d 3D rectangle red (`r1812`).

### 3.2 What blocks i915 / xe / amdgpu [doc + ladders]

The shared closure is ~550 names; per-driver tails are 250-400 (`LINUXKPI-PLAN.md` section 3). Still missing as shim runtime (all testable in the host/QEMU harness, no GPU needed to build):

| Group | Needed by | State |
|---|---|---|
| time/wait functions, workqueue (real kthreads), `seq_file`/`debugfs`, `dev_name` | all | the bulk of the "undefined" count (`GPU-PLAN.md` ~line 252); the generic part still sits in `wifi_time/wifi_sched` (`r1707`) |
| ttm, drm_sched, drm_gpuvm, drm_suballoc | amdgpu, xe | libs listed in `drmbase.libs`; measured together with their undefined set |
| i2c core + algo-bit (DDC), pwm, backlight class | i915/amdgpu eDP | none |
| hdmi infoframes, audio component | i915/amdgpu | none |
| ACPI OpRegion/VBT, `_DSM`, video, ATIF | i915, amdgpu | none |
| mmu_notifier, userptr, shmem | i915/amdgpu | refuse userptr first (Mesa can live without) |
| x86 arch (clflush, wbinvd, PAT/WC, MSR) | i915, amdgpu | kernel exports needed |
| firmware (`request_firmware`) | all | `k_fwreq` exists, hash-bound |

Order that gives a first real result: (1) workqueue/time/debugfs until the `i915` display units *link*, (2) i2c + ACPI opregion read-only, (3) bind on a fake device in QEMU (planned gate G4a), (4) HP Gen9 / Surface Gen12 over the bridge.
The link closure is mechanical and measurable (the ratchet only moves down), which makes it suitable for sub-workers.

**Strategy tension (needs a Boss decision).** Two Intel 3D routes run in parallel: the native RCS driver (`igrcs.fi`, `rcs3d12`, `rcseu12`, E4d red) and `lkpi-i915` (G4a/G4b). The native path already owns what is
device-proven (display flip, blit, compositor). Native 3D needs the equivalent of Mesa's BLORP/anv state handling per generation. FreeBSD took the shim route: 6.12 DRM drivers reached 15.1, with ongoing amdgpu/i915
panics reported in linuxkpi code [web], so the route is real but has a long maintenance tail.
Recommendation [judgement]: keep native for display and the 2D engine (small, proven, boots without Linux code), give 3D to lkpi-i915 + Mesa anv, and stop native 3D after the E4d diagnosis (`r1812`) unless that finishes in one more device round.
This matches `DRIVER-TIERS.md` (compat is an optional signed download; the base image stays Linux-free).

### 3.3 Device report -> catalog -> offer (extends `r1820`)

Existing pieces: `hwinv` (PCI/USB/ACPI ids), `/proc/drivers` `drv=none`, `drvctl match` (kernel specificity rule), signed packages, `tools/drvfeed`, `tools/drvpolicy`, `tools/drvrequires`. Missing: the catalog and the UI.

1. **Catalog** = one signed text file in the OTA feed, `drvcatalog`, rows `<match-line> <package> <tier> <size> <min-abi>` with the same match grammar as `driver.inf`; generated from the `driver.inf` files of the store build, so it cannot disagree with them.
2. **Local match**: `drvctl offer` runs the existing match code over devices with `src=none`; works offline against the cached catalog (the installer stick carries a snapshot).
3. **Offer**: Settings -> Devices shows "Wi-Fi AX201: driver available (compat, 3.1 MB)" with Install; `tier=compat` needs one confirmation ("uses a Linux driver, runs with full kernel privileges", which is true today); firmware arrives with the package, hash-bound by `fw=`.
4. **Report** (the upload of `r1820`) stays opt-in and sends only ids and driver state, never serial numbers; the server can then rank which unclaimed ids matter.
5. **Safety**: auto-offer, never auto-load; a failed bind records `drv=failed` and bans the package for that device id (existing `ban`), which covers the "boot loop after a bad driver" case (`r45`).
6. Enforce `rights=` at the `ksym` boundary (`pci-cfg,mmio,irq,dma,fw`): a module that never declared `dma` cannot call the DMA exports. It does not stop a malicious ring-0 module, but it catches accidents and keeps the manifest honest.

## 4. Desktop / shell UX vs Windows 11, macOS, GNOME, KDE

Sources: `docs/WIN11-PARITAET.md` (23.10., partly stale), code listing of `kernel/user`, `etc/hotkeys.conf`. Items I could not trace in code are marked [verify].

| Area | OrientOS today | Reference | Gap |
|---|---|---|---|
| Desktop icons | `deskicons.fi` + 13 modules show raw directory entries, including `.osp` bundles; no link type | `.lnk` / alias / `.desktop` launchers, arrow overlay, hidden extension | **shortcut type missing** |
| File types | central registry in progress (other worker, `lib/filetype`, `r1816-r1818`) | per-type default app, "always use" | in progress |
| Start menu | `launcher` (17 modules): ranking (`startrank`), categories, settings pages as hits (`startsettings`), pins, MRU | pinned/recommended/all apps, search | recent files missing (`r41`) |
| Search | start-menu search + file-name index `nidx` + `deepindex.fi`; task-manager search `tmsearch` | Spotlight / Windows search with content, actions, calculator, units | one search service for Start/Explorer/Settings (`r41`) |
| Notifications | toast `notecard` + history `notifc` | actions on toasts, per-app groups, DND/focus, per-app mute | actions, DND, per-app settings [verify] |
| Quick settings | `qs.fi` with tiles/sliders, net/modes/media | Win11 flyout with edit mode | edit mode [verify] |
| Shortcuts | Alt+Tab, Win+arrows, snap in the WM; app hotkeys only as `ctrl+alt+key app.action` in `/etc/hotkeys.conf` (2 lines shipped, `hotkeyd` requires Ctrl+Alt) | Win+D/E/R/L/I/A/V/Tab, Cmd+Space | system shortcut table + Settings page [verify which Win+ keys exist; `KB_SUPER` is read in `wmcpath.fi`] |
| Virtual desktops | `taskview.fi`; plugin registry mentions desktops (`r1534`) | Win11 desktops, GNOME workspaces, KDE activities | [verify] |
| Windows | snap (drag, arrows), tile mode (`kernel/ui/tile.fi`, 2,596 lines), Alt+Tab panel | snap layouts + assist, groups | layout flyout, assist (rows 8-10 of the Win11 doc) |
| Settings | 91 modules, capability checks, manifest, undo, bus-owned writes | settings search, deep links | `settingsd` single source (AUDIT-2) |
| Clipboard / screenshots / widgets | `cliphist`, `snip`, `widgetboard.fi` | Win+V, Win+Shift+S, widgets | present (widgets demo level) |

### 4.1 Shortcut file type (`.osl`) - proposal

Why: desktop and Explorer show the real thing (a file or an `.osp` bundle). Pinning an app, folder or URL to the desktop means a copy or is impossible, and the Start-menu pin list (`lnpins`) is a private format.

Format: text, UTF-8, `key=value`, like `.desktop` and the repo's other `.conf` files. A binary `.lnk` is rejected: MS-SHLLINK is a header plus ID lists, link-info and extra-data blocks in little-endian structs [web], none of which is useful here.

```
# Osum shortcut v1
kind=app|file|folder|url|action
target=app:notes            # app id, absolute path, uri or bus action
args=--new
name=Notes                  # optional, defaults to the target's display name
icon=                       # optional override, defaults to the target's icon
workdir=
id=<inode-or-app-id>        # kind=file|folder only: second key to re-find the target after a rename (macOS alias idea)
```

Rules:
- `kind=app` resolves through the app registry (`appdir`), so rename or update does not break it; uninstall removes every shortcut with `target=app:<name>` (part of the cleanliness gate, 2.3 item 6).
- Display: the file-type registry gets kind `shortcut`; icon = target icon + arrow overlay; the label never shows `.osl`; double click opens the target through the normal handler path (`handler.fi`), so rights and sandbox rules apply to the *target*.
- Broken target: warning icon, context action "Fix: search target by `id=`"; never auto-delete.
- Creation: Explorer "Create shortcut", Alt-drag, Start menu "Pin to desktop", `opk install` option "Add to desktop".
- Import (read only): `.desktop` (`Exec=`, `Icon=`, `Name=` map 1:1 and are already parsed by `tools/foreignapps`) and `.lnk` (target string only, to turn Wine installer Start-menu entries into packages, 2.3 item 5).
- `.osp` bundles on the desktop should render as the app icon without extension even without a shortcut (registry kind `app-bundle`; coordinate with `lib/filetype`).
- Effort M (format + parser S, rendering through `kernel/user/fileicon.fi` S, creation paths M); risk low (new type, nothing existing changes).

### 4.2 Idea list by value/effort

| # | Idea | Value | Effort | Note |
|---|---|---|---|---|
| 1 | Shortcut type `.osl` (4.1) | H | M | desktop, Start pins, Wine/foreign installers |
| 2 | One search service (apps, settings, files, recent, calculator, units) behind Start, Explorer, Settings | H | M | `r41`, reuse `nidx`, `startrank` |
| 3 | Notification actions, per-app grouping, DND, per-app mute | H | M | right `notify` is already enforced |
| 4 | Global shortcut table (`/etc/hotkeys.d`, Win-key defaults, Settings page, conflict view) | M | S-M | `hotkeyd` accepts only Ctrl+Alt bindings today |
| 5 | App info page (storage, data, permissions, force stop, uninstall) | H | M-L | `APP-RECHTE` stage 6 |
| 6 | Ask-on-first-use permission dialog | H | M | 2.3 item 7 |
| 7 | Snap layouts flyout + snap assist | M | M | Win11 doc rows 8-10 |
| 8 | "Open with" -> "Always use this app" | M | S | `r1816` |
| 9 | Per-app volume in quick settings | M | M | `qsmix.fi` exists |
| 10 | Recents + pinned folders in the Explorer sidebar | M | S | |
| 11 | Undo for file operations incl. trash restore | M | M | `trashbin` exists |
| 12 | Touch: edge swipes, on-screen keyboard follows focus | M | M | Surface touch is new (`r1815`) |
| 13 | Quick-settings edit mode | L | S | |
| 14 | Night light / DND schedules | L | S | `r804` tracks a toggle bug |

## 5. Kernel and system architecture

### 5.1 Layering and structure [measured/doc]

- `tools/layers` ranks: ext < std < syslib < framework < kernel < app; the kernel never imports `kernel/user`; 0 upward imports. But **324 ring-0 files form one strongly connected import group** and 39 files are > 2,000 lines
  (both numbers from `docs/LAYERS.md`, not re-measured; my own count by line is 20 files > 2,000). One strongly connected ring 0 means no subsystem can be built, tested or replaced alone; the driver-descriptor work (AUDIT-5) is the way out.
- Window manager and terminal live in the kernel (34,759 lines, AUDIT-1); the userland `wmd` exists in parallel, GPU compose in `wmd` is parked and default off.
- IPC: `kernel/ipc` has 13 files (`tip`, `mqueue`, `handle`, `cap`, `share`, `keystore`, `appfs`, `perm`, `privcaps`, `async`, ...); the userland broker `orientbus` (rights by label, grants with expiry, audit) is the app-facing IPC;
  Linux-compatible Unix sockets with SCM_RIGHTS carry Wine/Mesa/Wayland. The design is a monolithic kernel with a capability-flavoured user API, not a microkernel, and should not pretend to be one.
  Fuchsia's DFv2 model [web] is the useful idea for drivers: bind rules are data (our `match` lines), composite devices (Surface SAM keyboard over SPI/UART + ACPI) are explicit nodes.

### 5.2 Security [measured/doc]

| Mechanism | State | Evidence |
|---|---|---|
| SMEP/SMAP | present, boot words switch them off for tests | `kernel/arch/x86_64/guard.fi` |
| NX in ring 3 | present (doc, 07.10.) | `docs/GAP-ANALYSE-0710.md` X5 |
| W^X in kernel, guard pages, stack ASLR | "not in main" on 07.10.; no ASLR in `kernel/mm`, `kernel/ldr`, `kernel/sys` (grep) | **verify and close** |
| seccomp (classic BPF, filter chain, TSYNC) | done; a real Firefox content-sandbox run is not verified | `docs/seccomp.md` |
| Signed modules/packages | Ed25519 `.omod`, `driver.inf.sig`, `.opk`; revocation list | `DRIVER-STORE.md` |
| App sandbox | opt-in (section 2) | |
| IOMMU | DMAR parser + words; no enforcement for store drivers | `r476` |
| Dangerous procfs triggers | `/proc/watchdog_hang` freezes the machine when read | AUDIT-17 |

### 5.3 Stability [doc + KNOWLEDGE]

- HP freeze (16.12., `r1800`): black screen + fan at max after >= 9,909 s, only a 30 s power reset helps, cause **not proven**; evidence tooling on disk (`tools/qa/hw_walk/soak`). Surface/HP WLAN dead after the first boot of a new kernel
  (`r1800`, `r1801`), cured by a cold start; cause not proven. Both are "after OTA / after many hours" bugs that QEMU gates cannot see.
- Known red gates on main (`KNOWLEDGE.md`): `kstateaudit`, `audit`, `ramback`, `desktop`, `fbfmt`, `fbperf`, `devmode`, `updtray`, `actionbus`, `osupdate` section 17, `drvhw`, `compatqemu`; `expected-red.txt` has 113 lines.
  A red baseline of this size hides new regressions.
- Proposal: a **post-OTA health canary on the device**: after an applied update the device writes a boot/WLAN/GPU health record (`klog` soak lines already exist) and the feed publisher reads the last N records of the test devices before promoting a build to `stable`.
  Reuses `klogd`, `soak.sh` and the trial/promote logic of the stand (`docs/OTA.md`).

### 5.4 Performance vs Linux [measured: `docs/speed-osum-vs-linux.md`, paired VM runs, ratio = Osum/Linux]

- At or better than Linux: getpid 0.36, lseek 0.54, pipe/socketpair/futex/epoll round trips 0.13-0.23, fork+exec 0.78, cold file reads 0.07-0.49, mmap 0.89, fsync writes 0.30-0.75.
- Near parity (1.0-1.3): fstat, warm reads 4 KiB-16 MiB, 4 KiB read() loop 1.25, open/close 1.04, stat 1.19, pthread create 1.03.
- **Slow**: create+write+close 4.94, unlink 4.88, mkdir 3.54, rename 3.53, 64 MiB buffered write 7.37 (budget 8.8), 4 KiB write 2.27, opendir+readdir(100) 2.15; `vfork` 1.05 is red against budget 1.0; TCP loopback is "unsupported" in the matrix (loopback needs a NIC, `r153`).
- The analysis note of 11.11. is stale (it describes a 256-slot page cache and 480x warm-read gaps that the matrix no longer shows); regenerate it.
- Proposal order: (1) loopback without a NIC (also unblocks nginx, Node, dev tools, `r153`), (2) metadata path (`r65`: dentry cache with negative entries, journal batching, directory index), (3) large buffered write path, (4) keep `vfork` in the ratchet.
- Desktop-relevant numbers are better than the syscall ones: Surface compositor worst frame 15 ms vs 67 ms with the copy engine (`r1810`); WC back buffer sync 452-548 cycles vs 1.3-1.9 M.

## 6. Prioritised TOP-30

Value H/M/L, effort S/M/L, risk L/M/H. "R" = already on the roadmap (no duplicate added); "NEW" = added to the roadmap group "Research 12/2026".

| # | Action | Value | Effort | Risk | Roadmap |
|---|---|---|---|---|---|
| 1 | Sandbox default-on: manifest rule + log-only audit of shipped apps + flip | H | M | M | R `r1633` |
| 2 | File-picker portal (fd/grant handoff from `dialogd`) | H | M | M | part of `r1633`, spec in 2.3 |
| 3 | `runtime-glibc-debian13` package | H | M | M | R `r1825` |
| 4 | Shortcut type `.osl` + desktop/Explorer/Start integration | H | M | L | NEW |
| 5 | Uninstall cleanliness gate (install/use/uninstall tree diff) | H | S | L | NEW |
| 6 | Driver offer flow: signed catalog + `drvctl offer` + Settings card | H | M | L | R `r1820` (design in 3.3) |
| 7 | i915 link-closure burn-down to a first fake-device bind | H | L | M | NEW (amdgpu: R `r1707`) |
| 8 | Decide the Intel 3D route: native RCS vs lkpi-i915 (Boss decision) | H | S | L | NEW |
| 9 | Settings single source `settingsd` | H | M | M | R `r1125` |
| 10 | Move the desktop out of the kernel (`wmd` default) | H | L | H | R `r1124` |
| 11 | Per-app `/data` lifecycle: create, clear, keep/delete on uninstall, app-info page | H | M | L | NEW (+ `r1631`) |
| 12 | Notification actions, grouping, DND | H | M | L | NEW |
| 13 | Ask-on-first-use permission dialog | M | M | L | part of `r1631`; spec 2.3 |
| 14 | ASLR (stack, mmap, PIE) and kernel W^X / guard-page audit | M | M | M | NEW |
| 15 | Gate registry diet (merge numbered variants, retire, budgets, quick tier < 60 min) | H | M | L | NEW |
| 16 | Docs archive + freshness header check + fix the 4 stale docs | M | S | L | NEW |
| 17 | `audit` ratchet re-baseline with area budgets (gate is red) | M | S | L | NEW |
| 18 | Group `kernel/user` flat files into app folders (prep for the move) | M | M | L | NEW (+ `r1136`) |
| 19 | Driver `rights=` enforcement at ksym; ring-3 isolation later | M | M | M | NEW (+ `r476`) |
| 20 | Wine per-app prefix + `.msi`/`.msix` install path, `Z:` confinement | M | L | M | NEW (+ `r1827`) |
| 21 | Shared fUi runtime (measure the shared part first) | M | M | M | NEW |
| 22 | English gate for scripts/paths + rename `pruef`/`belege`/`pakete/*/rezept` | M | M | L | NEW (+ `r1139`) |
| 23 | Test modules out of the product kernel (33) | M | M | L | R `r1127` |
| 24 | Driver model (descriptors, PCI match tables, init levels) | H | L | M | R `r1128` |
| 25 | Global shortcut table + Settings page (Win-key defaults, conflict view) | M | S-M | L | NEW |
| 26 | Post-OTA health canary before promoting to stable | H | M | L | NEW |
| 27 | Metadata-path performance (create/unlink/rename/mkdir 3.5-4.9x) | M | L | M | R `r65` |
| 28 | TCP loopback without a NIC | M | S-M | L | R `r153` |
| 29 | One search service | H | M | L | R `r41` |
| 30 | HP freeze root cause (soak with the right words, hang watch) | H | L | M | R `r1800` |

Dependencies: 1 needs 2; 4 needs the file-type registry; 5 needs 4 and 11; 20 needs `runtime-wine`, 1 and 2; 7 needs the outcome of 8; 18 comes before AUDIT-13.

Addendum (drivers incl. GPU/NVIDIA, native-only leaks, per-folder grants + Steam, search providers; roadmap r1845-r1855): `docs/research/DRIVERS-SANDBOX-SEARCH-2026-12.md`.

## 7. Sources

- Flatpak portals and document portal: https://github.com/flatpak/flatpak/wiki/Portals , https://docs.flatpak.org/en/latest/sandbox-permissions.html , https://blogs.gnome.org/mclasen/2018/07/19/flatpak-a-look-behind-the-portal/
- MSIX containerization and flexible virtualization: https://learn.microsoft.com/windows/msix/msix-containerization-overview , https://learn.microsoft.com/windows/msix/desktop/flexible-virtualization
- FreeBSD drm-kmod / LinuxKPI: https://www.freebsd.org/status/report-2026-04-2026-06/drm-drivers/ , https://lists.freebsd.org/archives/freebsd-current/2026-April/010169.html , https://bugs.freebsd.org/bugzilla/show_bug.cgi?id=297250
- Fuchsia DFv2 bind rules and composite nodes: https://fuchsia.dev/docs/development/drivers/developer_guide/composite-node , https://fuchsia.googlesource.com/fuchsia/+/HEAD/docs/concepts/drivers/driver_binding.md
- Windows shell link format: https://learn.microsoft.com/openspecs/windows_protocols/ms-shllink/
- Wine msiexec per prefix, Wine is not a sandbox (`Z:`), Bottles: https://wiki.archlinux.org/title/wine , https://wiki.archlinux.org/title/Bottles , https://manpages.debian.org/trixie/wine/msiexec.1.en.html

## 8. Limits of this research

- Read-only; no device or QEMU run. Nothing in sections 4-5 about on-device behaviour is newly verified.
- Items marked [verify] were not traced in code (notification actions, Win-key defaults, virtual desktops, quick-settings edit mode).
- German-text counts are word probes (false positives possible); the `.fi` file list is reproducible with the grep in 1.2 item 4.
- `docs/LAYERS.md` numbers (324-file cycle, 39 giants) come from that doc, not from a re-measurement today.
- Effort/value figures are judgement.
