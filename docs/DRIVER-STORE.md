# DRIVER-STORE — signed driver packages (K-014, D1+D3+D4), 24.10.2026

Status: **format + host tool done and gated; kernel index/auto-bind/drvctl NOT built yet** (see "Open"). Nothing here changes a built-in driver.

## 1. Package format (done: `tools/drvstore/mkpkg.py`, gate `tools/drvstore/host.sh` 8/0)

Directory `/lib/drivers/<name>/`:

| File | Content |
|---|---|
| `driver.inf` | text manifest, at most 1536 bytes, `key=value` lines, `#` comments |
| `driver.inf.sig` | 64 bytes Ed25519 over the exact bytes of `driver.inf`, **same key** as `.omod` and `/lib/omod.sperre` (seed outside the repo, see §8; public key compiled into the kernel) |
| `<module>.omod` | signed module (`tools/module/mkomod.py`, format unchanged) |

Manifest keys:

| Key | Rule |
|---|---|
| `name` | `[a-z0-9][a-z0-9_-]{0,22}`, must equal the directory name |
| `version`, `abi`, `rank` | decimal; `abi` must equal `ksym.ABI`; `rank` 0..255 |
| `module` | file name in the same directory, `[A-Za-z0-9][A-Za-z0-9._-]{0,30}` |
| `rights` | optional list: `pci-cfg,mmio,irq,dma,fw,usb,acpi,mouse-slot` |
| `fw` | optional `file:sha256hex` (for `fw.request`, D3) |
| `slot` | optional, `mouse` (binds into `modidx.SLOT_MOUSE`) or `aux` |
| `bind` | optional, `auto` (default) or `manual`. A `manual` package is never bound at boot, after install or by the feed; only `drvctl load <name>` binds it (LinuxKPI drivers not yet proven on hardware: `compat/linuxkpi/bind-manual.txt`, empty since `lkpi-i915` runs on both laptops). `load` binds PCI functions only, so a `manual` USB or ACPI package never binds. Kernels without the key reject the package |
| `match` | 1..8 lines: `pci VVVV:DDDD[:SSSS:ssss]`, `pciclass CCSS[:PP]`, `usb VVVV:PPPP`, `acpi HID` |

Selection rule (planned for the kernel): specificity (`pci` with subsystem > `pci` > `pciclass` with prog-if > `pciclass` > `usb`/`acpi` exact) first, then `rank`, then `version`; a built-in driver that already claims the device (`drvreg.claimed`) always wins.

Any unknown key, duplicate key, bad id, missing `name/version/abi/module`, or no `match` line makes the package invalid. An invalid package never loads.

Host tool: `mkpkg.py build <outdir> --name N --module M.omod --match "pci 1234:11e8" ...` and `mkpkg.py check <pkgdir>`. Broken variants for gates are built by the tool itself (`--bad-sig`, `--tamper`, `--garbage`, `--no-module`), not patched afterwards.

## 2. Planned kernel flow (not built)

1. After the root is mounted: scan `/lib/drivers`, verify each `driver.inf.sig`, parse, build an index (hardware id -> package) without loading any `.omod`.
2. For every PCI/USB/ACPI device without a built-in driver pick the best package, write a device context into `kstate.MODULE_OFF + 0x1800` (bus, ids, subsystem, bdf, bar0), call `module.load` (signature, revocation list, ABI), one error line on failure, boot continues.
3. `/proc/drivers` gets one line per device (id, driver, source `builtin|store|-`, bind result); devices without driver show `drv=none`.
4. `drvctl list|match|install|remove|ban`: `install` verifies the signature before copying to `/lib/drivers`; `ban` is a local deny list `/etc/drivers.deny` (the signed revocation list can only be produced on the host: the private key is not on the target).
5. Word `nostore` (planned bit 1195) switches the whole thing off (counter-proof).

## 3. Test hardware ids (HP EliteBook x360 1030 G2, read under Windows)

`pci 8086:24fd:8086:9010` WLAN 8265 (built-in `iwl` claims it; the store must not touch it), `pci 8086:9d60..9d62` LPSS I2C, `pci 8086:5916` HD 620, `pci 8086:9d71` HDA, `usb 8087:0a2b` Bluetooth, `usb 05c8:0396` / `05c8:080b` webcam, `acpi ALP0016` touchpad, `acpi WCOM481A` touchscreen, `acpi INTC816` ISH. Source: `data/projects_kb/orientos/hwdata/hp-x360-1030g2-ids.md`.

## 4. Security (honest)

- Everything runs in ring 0. A correctly signed but faulty module crashes the kernel (measured in `tools/module/run.sh` section 7). Signature proves origin, not correctness.
- No IOMMU: a loaded driver can DMA anywhere (`DRIVER-ARCHITECTURE.md` D5/D6).
- `rights=` is parsed and will be logged; **not enforced** for `.omod` yet (D4 open).
- Deleting `/lib/omod.sperre` unlocks everything on that list, but not the compiled-in floor (section 8).
- A manifest signature binds only the manifest; the module is bound by its own signature. A validly signed old module paired with a new manifest is possible until the manifest carries the module signature hash (planned: `module-sig=` key).

## 5. Kernel part (built 24.10.2026, gate `tools/drvstore/run.sh`)

- `kernel/bus/drvinf.fi`: manifest parser (same grammar as `mkpkg.py`), record layout, match specificity.
- `kernel/bus/drvstore.fi`: scan `/lib/drivers`, signature check (`module.signatur_gilt`), ABI check, module file check, local deny list `/etc/drivers.deny` (one package name per line), index (16 packages), PCI auto-bind for devices no built-in row claims (`drvreg.claimed`). Boot lines `drvstore: pkgs=N valid=M`, `drvstore: pkg <name> ok|rejected <code>`, `drvstore: bind <name> -> pci ...`.
- Reject codes: 1 syntax, 2 key, 3 duplicate, 4 name, 5 name != dir, 6 number, 7 module, 8 right, 9 fw, 10 slot, 11 missing key, 12 match, 13 no match, 14 too many, 15 too big, 20 signature, 21 ABI, 22 module file missing, 23 file missing.
- Device context for the module at `state + 0xAA800` (`kstate.MODULE_OFF + 0x1800`): +0 version 1, +8 bus (1 pci), +16 vendor, +24 device, +32 subsys (vendor<<16|device), +40 class<<8|sub, +48 prog-if, +56 bdf, +64 BAR0 mapped (only with `rights=mmio`, which also enables memory decode), +72 irq line, +80 pci index, +88 BAR0 physical.
- `/proc/drivers`: old registry table, then `# devices` with one line per PCI/USB/ACPI device: `drv=<name> src=builtin|store|none bind=bound|failed|seen|-`, plus `store=on pkgs= valid= bound= failed=` or `store=off`.
- Word `nostore` (bit 1195) skips scan and bind.
- Demo: `module/store/edudemo.fi` binds QEMU `edu` (1234:11e8), reads the id register and a liveness register through BAR0.

## 6. drvctl and fw.request (built 24.10.2026, gate `tools/drvstore/run.sh` 70/0)

- `drvctl list`: one line per `/lib/drivers/<name>`: `version= rank= sig=ok|bad|missing`, plus `invalid` (wrong ABI, missing module, unknown manifest line) and `banned`; ends with `packages=N valid=M` (same count as the kernel scan).
- `drvctl match <pci|pciclass|usb|acpi> <id>`: best package with the kernel rule (specificity, then rank, then version); banned and invalid packages are skipped. `pci` ids: `VVVV:DDDD` or `VVVV:DDDD:SSSS:ssss`; `pciclass`: `CCSS` or `CCSS:PP`.
- `drvctl install <dir>`: verifies `driver.inf.sig` (Ed25519, same key as the kernel) before anything is copied; copies manifest, signature and module to `/lib/drivers/<name>`; takes effect at the next boot.
- `drvctl remove <name>`, `drvctl ban <name>`, `drvctl unload <name>` (section 8) (appends to `/etc/drivers.deny`); names are validated (`[a-z0-9_-]`, no paths).
- `fw.request`: kernel symbol `k_fwreq(name, sha256_32_bytes, dst, cap) -> length (0 = refused)`, in `kernel/bus/drvfw.fi`. Needs the manifest right `fw`, a `fw=` key, name and hash equal to the signed manifest, and the SHA-256 of `/lib/firmware/<name>` must match. Errors are printed as `drvstore: fw <pkg> error N`: 2 no right, 3 no fw key, 4 name, 5 hash differs from module, 6 file missing, 7 too big, 8 read, 9 digest mismatch.
- `ksym` has 14 symbols now (`k_fwreq` appended, ABI unchanged).

## 7. Open

USB/ACPI auto-bind (only PCI binds; USB/ACPI are listed), hot-plug rescan, rights enforcement besides `mmio` and `fw`, PS/2 mouse via store, `drvctl` has no live rescan (active after reboot).

## 8. Trusted keys, revocation floor, reference counts (r16, 25.10.2026, gate `tools/drvpolicy/run.sh` 47/0)

- `tools/module/mkpolicy.py --profile release|transition|test` turns `tools/module/keys.<profile>` (hex public keys, max 4) and `tools/module/banfloor.txt` (hex `.omod` signatures, max 64) into `lib/modpolicy/policydata.fi`. Kernel (`ldr/modpolicy.fi`, `module.signature_valid`) and `drvctl` (`drvpkg.verify_dir`) both read it through `lib/modpolicy/policyhex.fi`; a signature is valid if ANY listed key verifies it.
- Key rotation (r1423, 10.12.2026): the old development seed was committed to the public repo, so it is compromised. Private seeds now live only in `OSUM_KEY_DIR` (default `/root/jarvis/secrets/osum`, mode 600): `release.seed` (new) and `dev.seed` (the old one, for test builds). `tools/module/signkey.py` resolves them; every signing tool defaults to `OSUM_MODULE_SEED` or `dev.seed`. The checked-in `policydata.fi` is the TEST policy (gates and their build caches use the plain tree); release and transition builds compile against a `lib/` copy with a generated policy (`tools/lib/keyprofile.sh`; release = release key only, `TEST_BUILD false`, kernel and user programs such as `drvctl`). `mkpolicy` refuses a release policy that lists a key from `keys.revoked`. `*.seed` is in `.gitignore`; gate `drvpolicy` fails on any tracked seed or PEM private key.
- Profiles in `tools/build-kernel.sh --key-profile` (env `OSUM_KEY_PROFILE`): `release` (default with `--product`; `usbimg/build.sh` for public/universal images, `ota/feed-dev.sh`), `test` (default otherwise: gates; trusts dev + release key, honours `testmode=1`), `transition` (dev + release key, no testmode: every non-public USB image, and the rollout step for devices that still run dev-signed modules). Public/universal images export `OSUM_MODULE_SEED=release.seed`, so the packages they carry are release-signed.
- `testmode=1` in `/etc/drvstore.conf` (r1424) only works when `policydata.TEST_BUILD` is true; release and transition kernels ignore it (`module.set_test_mode`, `drvstore.read_conf`).
- `tools/build-kernel.sh --module-keys FILE --ban-floor FILE` builds a kernel with another key list / floor (copy of `lib/`, build cache key includes it).
- Floor: `check_banlist` tests the compiled-in floor before looking at `/lib/omod.sperre`. A floor module is refused (`gesperrt`) with no list on disk; deleting the list file cannot unlock it.
- Reference counts: `module.ref/unref/refs_of`; the store takes one reference per device bound to a package module. `module.entladen` refuses (returns false, counter `busy_count`) while references exist. Word `drvunload` (bit 1204) makes the boot try to unload every store module, release its references, and unload again (`drvstore: unload <name> refused refs=N` then `ok`).
- Hot unload (r16, 26.10.2026): `drvctl unload <name>` writes `unload <name>` to `/dev/drvctl` (root only, hidden from `ls /dev`) and reads the answer back: `unload <name> ok`, `... idle` (valid package, nothing loaded), `... none` (no valid package of that name), `... busy refs=N` (some holder besides the store's own per-device references; nothing changes). On `ok` the store drops its references, `module.entladen` runs `module_exit` and returns the frames, the binds are marked released (`/proc/drivers` shows the device as `drv=none`, `bound=` falls). Exit code 0 only for `ok`. The kernel logs `drvstore: ctl unload <name> <code>` (0 ok, 1 none, 2 idle, 3 busy). Word `drvhold` (bit 1207) makes the store take one extra reference per bound device, which is the busy case in the gate. No automatic rebind at run time: the package binds again at the next boot.
- Slot callers outside the store (r16, 30.10.2026): every call from the kernel into a slot module goes through `modtab.acquire(slot, op)` / `modtab.release(slot)` (mouse stub `ps2m-aus.fi`, `auxslot.fi`); the in-flight count is atomic. `module.entladen` calls `modtab.quiesce` first: it closes the slot, waits for in-flight calls (`DRAIN_SPINS`) and, on timeout, reopens the slot and refuses (`busy`). Test word `slothold` leaves one call in flight per bound slot package, which is the busy case in the gate.
- Wi-Fi table and unload (11.12.2026): a compat package that registered its mac80211 table (`k_wifi_register`, `kernel/net/lkwifi.fi`) leaves function pointers into its provider module. Before `drvctl unload` frees anything, the store calls `lkwifi.release_owner(rec)`: the table refuses new calls (`-ENODEV`), waits until the calls in flight have returned and forgets the pointers; if a call does not return in time the answer is `busy` and nothing changes. The wlan task then lets go of the device (`/proc/wlan`: `driver=waiting`). Regression: the Lenovo panicked in `lkwifi.call1` after `drvctl unload lkpi-rtw89` because iwlwifi and rtw89 never unregistered the table (they do now, `lkpi_wifi_glue_detach` first in `module_exit`). Gate `tools/lkpi80211/unload.sh` (`lkpiunload`): fake radio without unregistering, counter-proof on a kernel without the fix.
- Load answers (22.12.2026, gate `lkpii915load`): `drvctl load <name>` answers `load <name> ok bound=N` only for devices that really bound, `... failed` when every claimed device refused (module load error or a failed driver probe; the reason is the `drvstore: bind ... fail:` line), `... nodev` when no free device matches, `... loaded`, `... busy`, `... none`. Exit code 0 only for `ok`.
- Boot-loop protection and restart (`kernel/bus/drvguard.fi`, `drvrescue.fi`, `kernel/diag/bindwatch.fi`, gate `tools/bindrescue`): a package whose bind did not return is locked at the next start (`drvctl retry <name>` allows it again and loads it at once); one whose bind returned, but whose machine died within 30 s, gets one more try and is locked after the second such start in a row. A bind that stays in the kernel longer than its deadline (90 s, with an armed TCO watchdog three quarters of its time, 45 s by default; boot word `nmibind=<s>`), and a failed bind that had already taken over the display of a device still showing the picture, lock the package and restart the machine. The hang detector does the reporting and the reset (`/var/crash/*-hang.txt`, reason `bind` or `display`); words `nonmi` and `nminoreset` switch that off.
- Run-time rebind (r16, 30.10.2026): `drvctl load/reload` work for slot packages; after a run-time load into the mouse slot the store calls `slotattach.attach` (`kernel/ldr/slotattach.fi`), which runs the module's init op with the screen size via `ps2m.rebind`. A kernel with the built-in ps2m driver answers `false` (no controller re-init). Log line `drvstore: slot attach <n> ok|none`. Not attached during the boot-time bind (graphics start does that).

## 9. Second slot class and packages inside apps (r16, 26.10.2026, gate `tools/drvstore/run.sh`)

- Manifest `slot=aux` (next to `slot=mouse`). `modidx.SLOT_AUX = 1`; ops `A_INFO`, `A_CONTROL(state, cmd, arg)`, `A_STATUS` (ids in `kernel/ldr/modidx.fi`). Kernel consumer: `kernel/ldr/auxslot.fi`.
- Slot ownership is enforced: `module.load` allows only the slot the package was loaded for while `module_init` runs (`modtab.allow`); a bind into another slot returns 4 (`bind_rejects` counts it). The store refuses a second package for an occupied slot: `drvstore: bind <name> -> ... fail: slot busy` (code 40).
- `/dev/drvctl` commands `slots` (`slots mouse=<pkg|none> aux=<pkg|none>`) and `aux <cmd> <arg>` (`aux C A = V`, or `aux none`); userland `drvctl slots`, `drvctl aux <cmd> <arg>`. `/proc/drivers` has a `slots mouse=... aux=...` line.
- Packages are also scanned in `/apps/<name>.osp/lib/<pkg>/` (same files, same signature rules, same deny list). Boot lines carry ` app=<name>.osp`. A name already taken by an earlier package is rejected with code 25 (`/lib/drivers` is scanned first). Directories not ending in `.osp` are ignored. `drvctl list|match` cover both roots; `install`/`remove` only touch `/lib/drivers`; `unload`/`ban` work by name.
- Demo modules: `module/store/auxdemo.fi` (aux slot), `module/store/mousedemo.fi` (mouse slot), `module/store/auxrogue.fi` (tries to bind the mouse slot, refused).

## 10. Loose modules at normal boot (K-014b, 03.11.2026, gate `tools/drvloose/run.sh`)

- `kernel/bus/drvloose.fi`: after the PCI bind, `drvstore.init` scans `/apps/<name>.osp/lib/*.omod` (bare module files, no manifest). The file stem picks the slot from a small registry (`ps2maus`, `mousedemo` -> mouse, `auxdemo` -> aux); unknown stems are skipped silently.
- Rules: word `nostore` skips everything; `/etc/drivers.deny` lines match the stem (`banned`); an owned slot is never taken over (`slot busy`); `module.load` still checks signature, trusted keys, `/lib/omod.sperre` and the compiled-in revocation floor (`fail: gesperrt`). `.prog` directories are not scanned.
- Log: `drvstore: loose <stem> ok|banned|slot busy|fail: <reason> app=<app>.osp`. `drvctl slots` shows the owner, `drvctl unload <stem>` unloads it. Bare files are not counted as packages.

## 11. Sleep key (K-004b, 03.11.2026, gate `tools/s3/run.sh` section 9)

- The keyboard driver turns the ACPI Sleep key (E0 5F) into the same standby wish as the Start menu entry "Energie sparen" (`SP_STANDBY`); lid and idle time were already handled by `powerd`. Log line `hk: sleep`.

## 12. Tier key (05.11.2026, gate `tools/tiers/run.sh`)

- Manifest key `tier=native|compat` (optional, default native). Policy `/etc/drvstore.conf` line `tiers=native+compat` allows compat packages; otherwise code 26 at scan, `drvctl install` refuses. `drvctl list` shows the tier, `drvctl tiers` the policy. See `DRIVER-TIERS.md`.
- Late compat bind (05.12.2026, gate `tools/lkpi80211/ax201.sh`, slow-stick VM): `drvstore.init` binds only native packages. Compat packages (a whole Linux driver, MB-sized firmware) are bound by the `K_DRVLATE` task (`kernel/bus/drvlate.fi`, started after init) and print `drvstore: late bound=N failed=M`. Reason: the boot step watchdog (40 s per sub step) skipped the whole init on a slow USB stick, which left `bound=0 failed=0` and no bind attempt for the Surface AX201. The task then starts `wlan_auto`. Anything that reads `/proc/drivers` right after boot must wait for `late bound=`.

## 13. Driver feed and client (24.11.2026, gate `tools/drvfeed/run.sh` 51/0)

- Feed layout (flat, `ota fetch` takes no slashes): `drivers.tsv` + `drivers.tsv.sig` (Ed25519 by the catalog key, the one that signs `apps.tsv`, pinned in `storeapps`, override `/etc/store.catalog.pub`), `drv-<name>-<version>.drv` per package, `fw-<firmware name>` per firmware blob.
- Catalog `drivers.tsv`, header `OSUM-DRIVERS 1`, tab separated: `D name version tier size sha256 file title`, `M name <match line as in driver.inf>`, `W name fwname size sha256 file`. The catalog pins the SHA-256 of every bundle and firmware file, so one signature covers all parts.
- Bundle `.drv` (`tools/drvfeed/bundle.py`): `OSDRV1\n`, then entries `<name> <size>\n<bytes>`; names are package files (`driver.inf`, `driver.inf.sig`, `*.omod`) or `fw/<name>`. The bundle itself is unsigned: the manifest signature, the module signature and the manifest `fw=` hash carry the trust.
- Publisher: `tools/drvfeed/mkfeed.py <outdir> --seed <32 raw bytes> --pkg <dir>... --fw NAME=PATH` (refuses a firmware file whose hash differs from the manifest). First real entry: `compat/linuxkpi/iwlfeed.sh` (lkpi-iwlwifi, tier=compat, firmware 8265); not run yet.
- Client `/bin/drvfeed` (`kernel/user/drvfeed.fi`, parts in `kernel/user/drvfeed/`): `refresh` (fetch + verify + store `/var/store/drivers.tsv`), `list` (devices of `/proc/drivers` with `drv=none` or a store package: `state=missing|available|blocked|pending|installed|update`), `install <pkg>`, `install-file <file.drv>`, `auto`, `mode [ask|auto]` (`/etc/drvfeed.conf`, default ask: `auto` only lists proposals).
- Install order: bundle hash against the signed catalog, unpack to `/tmp/drvfeed/stage`, firmware hash against the catalog, manifest signature (`drvpkg.verify_dir`), manifest `fw=` hash against the staged firmware, `drvctl install`, firmware copied to `/lib/firmware`, `drvctl load`. Any failed check stops before anything is installed. Exit codes: 2 catalog, 3 unknown, 4 compat policy, 5 bundle hash, 7 firmware hash, 8 drvctl, 9 signature.
- Kernel: `load <name>` on `/dev/drvctl` rescans `/lib/drivers` for packages that were not in the boot index (`drvstore.scan_new`), so a freshly installed package binds without reboot. A package name that was rejected at boot and reinstalled still needs a reboot.
- Open: Store window tab, `store.drivers*` actions in `stored`, double click on `.drv`, USB/ACPI auto-bind, live feed publication (see roadmap r45).

## 14. A replaced package gets one trial start (31.12.2026, gate `tools/drvstore/trial.part.sh`)

An installed package is never overwritten by a new version. `drvctl install`, `opk` and `ota` (lines
`sysfile driverpkg`) all go through `kernel/user/drvinstall.fi`, which puts the new version into
`/lib/drivers/.next-<name>` (`drvcand.fi`). The kernel binds that candidate under a marker and one start decides
(`kernel/bus/drvtrial.fi`, markers `/var/lib/drvguard/{trial,kept,rejected}/<name>`):

| the start | result |
|---|---|
| driver without a screen: bind returns, machine survives 30 s or shuts down in order | kept |
| display driver: a person answers "yes" (`drvctl ask`, started by `ota boot`; or `drvctl keep <name>`) | kept |
| display driver: nobody answers in 300 s (boot word `drvkeep=<s>`), or "no" | restart, rejected |
| bind fails or leaves the screen dark | restart, rejected |
| machine dies, or is switched off before the answer | rejected at the next start |

Kept: the candidate replaces the package (old one stays `.prev-<name>`). Rejected: set aside as `.bad-<name>`; the
installed package binds again and is not locked. The same version is not fetched again; `drvctl retry <name>` offers
it once more. `/proc/drivers` shows `pkg <name> update-awaits-answer s=<n>` while a question is open.

The signature of a candidate that `ota` stages for a new kernel is checked by that kernel at boot (the running one may
not know its ABI or a rotated key); every file is already pinned by the signed update list. Clients from before this
change do not know `driverpkg` lines: they update kernel and programs, and the new `ota` then stages the drivers.
Not covered: shared firmware in `/lib/firmware` (`sysfile driver` lines) is still replaced in place.
