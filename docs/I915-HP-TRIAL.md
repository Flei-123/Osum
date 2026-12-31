# First load of i915 (HP 8086:5916 Kaby Lake, Surface Laptop 4 8086:9a49 Tiger Lake)

One package, `lkpi-i915`, serves both (`compat/linuxkpi/match-i915.txt`, firmware in `fw-i915.txt`). Sections 0 to 5
are written for the HP; section "Surface Laptop 4" lists what differs there and must be read first for that machine.

Roadmap r1974 / r1924 / r1925 (GPU-PLAN section 16, rungs M5 and M6). Run only after the device approval; nothing
here publishes anything.

**Result (26.12.2026, build 9540): both laptops run on i915 and load it by themselves at every start.** `t_i915` M5 and M6
pass, `t_gputri gl` and `vk` 100/100 on Mesa's Intel drivers, 0 resets, load visible in the task manager. The Surface
needs a kernel from 9540 on: older ones mix up module contexts between CPUs and link i915 against the Wi-Fi package's shim.
The package is `bind=auto` now. For the first load on a new GPU put `i915` back into `compat/linuxkpi/bind-manual.txt`
and build; the steps below assume that manual package.

## What protects the machine

| failure | what happens | proven in QEMU (`tools/bindrescue/run.sh`) |
|---|---|---|
| package installed, not loaded | never binds by itself (`bind=manual`), a reboot is always clean | yes |
| package installed with `bind=auto` | binds late, with the desktop up. A start that ends within 30 s of the bind marks the package `suspect`, a second one in a row `locked` (`kernel/bus/drvguard.fi`) | yes |
| probe is slow but healthy (over 10 s, under the bind deadline) | nothing: no restart, the driver binds | yes (`slow`, 15 s) |
| probe never returns (CPU alive) | bind deadline, 45 s on the HP (three quarters of the armed 60 s TCO watchdog, which a bind on CPU 0 starves; 90 s without watchdog; boot word `nmibind=<s>`), checked from the profiling NMI because a `drvctl load` runs with interrupts off (the 30 s abort of `ldr/modcall` needs the tick): restart, report `bind` | yes (`hang` with `nmibind=30`; `watchdog` on q35 with `wdt=36`) |
| CPU stops dead | hard-lockup detector of another CPU after 10 s: restart, report (TCO watchdog behind it) | hard-lockup yes, TCO: `tools/wdt` |
| probe fails after taking the display over | package locked, restart after 5 s | yes (scanout moved away on standard VGA) |
| next start | package `locked`, firmware picture, bridge helper signs in | yes |
| `/bin/drvctl retry lkpi-i915` on a locked package | unlocks **and loads at once** (`kernel/bus/drvstore.fi` `retry_locked`): run it only while someone looks at the panel, like a load | - |
| probe succeeds, no mode can be set (no panel found, AUX dead) | the load fails: package locked, restart after 5 s | host harness only (gate `lkpii915load`) |
| mode set reports success, picture wrong or black, **update** of an installed package | the update only runs on trial: without a "yes" within 300 s the machine restarts and the installed package binds again (`DRIVER-STORE.md` section 14) | yes (`tools/drvstore/trial.part.sh` black) |
| the same on the **first** load (nothing installed before) | **not detected**: `/bin/drvctl remove lkpi-i915`, then `/bin/reboot` over the bridge | - |

Not proven anywhere: a GPU hang that stalls the whole bus (the TCO watchdog is the last line then).
A person should be at the HP and look at the panel: a bridge screenshot reads the compositor's
buffer, not the panel.

## 0. Preconditions (all must hold, else stop)

| check | command on the HP | expected |
|---|---|---|
| build with this work | `/bin/cat /etc/osversion` | a build made from main after this document landed (older ones refuse the manifest key `bind`: safe) |
| kernel recovers faults on flow stacks | `/bin/cat /etc/osversion` | a build from a main that has `modguard.unwindable`. The module runs deferred work on stacks inside its image; an older kernel (build 9440 included) stops with EXCEPTION on a fault there instead of failing the call |
| bridge dev mode | `/apps/jarvisd.osp/bin/jarvisctl dev` | `Dev mode: ACTIVE` or `enabled`. Release permissions cannot run `t_i915`, write `/etc` or `/lib/firmware`. Dev mode comes with a `HP_DEV=1 tools/ota/republish-hp.sh` build (publishing is the manager's step) |
| watchdog | `/bin/cat /proc/watchdog` | `state armed` |
| hang detector | `/bin/cat /proc/cmdline` | no `nonmi`, no `nminoreset` (klog has `hang: on hard=`) |
| power | | on AC, lid open |

## 1. Build on the server, release-signed (the HP kernel trusts only that key)

```bash
cd <repo, merged main>
export OSUM_MODULE_SEED=$(python3 tools/module/signkey.py seed release)
LINUXKPI_TARBALL=/root/lkpi-src/dl612/linux-6.12.101.tar.xz \
    /root/jarvis/bin/heavy bash compat/linuxkpi/drmpkg.sh i915 <out>
python3 tools/drvstore/mkpkg.py check <out>/lkpi-i915 --seed "$OSUM_MODULE_SEED"      # OK
grep -E '^(bind|tier|match|fw)=' <out>/lkpi-i915/driver.inf # manual, compat, pci 8086:5916 + 9a49, both DMC pins
unset OSUM_MODULE_SEED
I915_OUT=<out> /root/jarvis/bin/heavy bash tools/drm/i915probe.sh        # gate green, keeps <out>/t_i915
```

## 2. Native display driver out of the way

`intelgpuoff` also releases the PCI claim of the built-in row (`drvreg.row_released`); without it `drvctl load` answers
`nodev`. Less state for i915 to take over, and a GPU boot word left on the HP (`intelgpucomp` was on entry 1) would start the
blitter, which makes the display claim refuse i915.

```bash
python3 tools/qa/hw_walk/gpu_trial.py --device hp words clean
python3 tools/qa/hw_walk/gpu_trial.py --device hp words add intelgpuoff
python3 tools/qa/hw_walk/gpu_trial.py --device hp reboot
```

Expected after the reboot: `/proc/intelgpu` says `intelgpu: off`, `/proc/gpu` `owner=kernel`, desktop on the panel.

## 3. Allow compat drivers, copy, install (no load)

Copy `driver.inf`, `driver.inf.sig`, `linuxkpi.omod`, `i915_drv.omod`, `kbl_dmc_ver1_04.bin` to `/tmp/lkpi-i915/` (the
other machine's blob, `tgl_dmc_ver2_12.bin`, is not needed here) and
`t_i915` to `/var/jarvis/t_i915` (each file is below the 4 MiB bridge limit); compare `/bin/shasum` with the server.

```
/bin/drvctl tiers                                                  # note the old value
/bin/cat /etc/drvstore.conf                                        # note it (missing on the HP so far)
/bin/sh -c "test ! -f /etc/drvstore.conf || /bin/cp /etc/drvstore.conf /var/jarvis/drvstore.conf.old"
/bin/sh -c "echo tiers=native+compat > /etc/drvstore.conf"
/bin/drvctl tiers                                                  # native+compat (the file; the kernel reads it at boot)
/bin/reboot                                                        # without it install answers "staged copy failed verification"
/bin/drvctl install /tmp/lkpi-i915                                 # installed lkpi-i915 (manual: load with drvctl load)
/bin/cp /tmp/lkpi-i915/kbl_dmc_ver1_04.bin /lib/firmware/kbl_dmc_ver1_04.bin
/bin/chmod 755 /var/jarvis/t_i915
/bin/drvctl list                                                   # pkg lkpi-i915 ... sig=ok manual tier=compat
/bin/reboot
```

After the reboot: `/bin/drvctl list` unchanged, klog has no `drvstore: bind lkpi-i915`, `/proc/gpu` `owner=kernel`.

## 4. Load (someone looks at the panel)

```
/bin/drvctl load lkpi-i915                                         # load lkpi-i915 ok bound=1
```

Expected klog, in this order: `lkpi: firmware 1 of 2 pinned files served` (the other machine's blob is not in
`/lib/firmware`; `drvfw firmware request failed code: 6` beside it is that blob), `lkpi: display claim for i915 granted`,
`Found KABYLAKE/ULT (device ID 5916)`, `lkpi: modeset <w>x<h> ok`, `lkpi: panel attached`; then `/proc/gpu`
`owner=i915` and the desktop on the panel. `lkpi: no picture after the display takeover` means the load failed and the
machine restarts.

## 5. Measure

```
/var/jarvis/t_i915 0x5916
```

Expected: `device` PASS `/dev/dri/renderD128`; M5 `chipset_id 0x5916`, `revision` (any value, note it),
`engines total=4 render=1`, `topology` with `eus>0` (GT2: 24), `memory_regions regions=1`, `m5 PASS`;
M6 `store PASS 100/100`, `resets PASS reset_count=0 active=0 pending=0`, `m6 PASS`; exit 0. Run it three times.

## Abort criteria

| seen | do |
|---|---|
| `load lkpi-i915 failed` / `locked` / `nodev` | stop. If the display was claimed the HP restarts itself; then step "evidence". No `drvctl retry` without somebody at the panel (it loads at once) |
| klog shows `lkpi: deadlock:` or `lkpi: BUG` | stop, keep klog: the line names the lock and the holder |
| HP gone from the bridge | wait 3 min (45 s bind deadline + boot). After 5 min press the reset button; the package will not load again |
| panel black or garbled, bridge alive | `/bin/reboot` |
| `store` FAIL, `resets` FAIL, or klog shows `GPU HANG` | stop, keep klog, `/bin/reboot` |
| second failure of any kind | stop the trial, report |

## Way back (also after success)

```
/bin/drvctl remove lkpi-i915                   # dev mode; first, or the next start loads it again
/bin/reboot
python3 tools/qa/hw_walk/gpu_trial.py --device hp words remove intelgpuoff        # server
/bin/rm /lib/firmware/kbl_dmc_ver1_04.bin /var/jarvis/t_i915
/bin/sh -c "test -f /var/jarvis/drvstore.conf.old && /bin/cp /var/jarvis/drvstore.conf.old /etc/drvstore.conf || /bin/rm /etc/drvstore.conf"
```

## Evidence to keep

`/bin/klog` (and `/var/log/klog*`), `/proc/gpu`, `/proc/intelgpu`, `/proc/cmdline`, `/proc/drivers`, `/bin/drvctl
list`, after any restart `/bin/ls /var/crash` and the newest `*-hang.txt` in it, the `t_i915` output.

## Surface Laptop 4 (8086:9a49, Tiger Lake GT2)

Written before the first load from the sources, the host harness (`hosttest/fake_intel.c`, machine `tgl`) and a read-only
look at the device; the load on build 9540 matched it (5 engines, 96 EUs, 2496x1664).

### What is different from the HP

| topic | Surface |
|---|---|
| watchdog | **none**: `/proc/watchdog` says `state absent` (no SMBus function, so no TCO). Nothing outside the CPUs resets a stalled bus: the person at the machine holds the power button |
| what still restarts it | bind deadline 90 s (profiling NMI), hard-lockup detector of another CPU (8 online), `crashrestart` (20 s after an exception), failed load after the takeover (5 s). All but the last three words of this row need the hang detector: see preconditions |
| native driver | drives the panel with its copy and compositor engines by default, so it must be off (`intelgpuoff`): then it never touches DMC, RC6, PSR, cursor or engines and there is nothing to hand over. Without the word it holds the PCI function and `drvctl load` answers `nodev` |
| firmware | `tgl_dmc_ver2_12.bin` (DMC 2.12, the version the pinned `intel_dmc.c` asks for). No GuC or HuC: `intel_uc.c` `uc_expand_default_options` sets `enable_guc=0` for Tiger Lake |
| VBT | from the ACPI OpRegion, handed to the driver as a copy (`k_gpu_opregion`, `kernel/bus/drvopregion.fi`). Without it i915 skips the Type-C ports and a USB-C monitor gets no output |
| driver feed and tiers | `tiers=native+compat` is already set and the Wi-Fi packages depend on it: **do not touch `/etc/drvstore.conf`** |

### Preconditions (all must hold, else stop)

| check | command on the Surface | expected |
|---|---|---|
| kernel | `/bin/cat /etc/osversion` | a build from a main that contains this package's sources (flow stacks and `modguard.unwindable`; build 9440 is too old) |
| dev mode | `/bin/jarvisctl dev` | `Dev mode: ACTIVE` |
| hang detector | right after a reboot (klog rotates): `/bin/sh -c "/bin/klog \| /bin/grep hang:"` | `hang: on, hard limit s and pmu version: 10 N` with N above 0 (in klog since the build after 9534). With N = 0 or no line **stop**: a bind that hangs would not restart |
| boot words | `/bin/cat /proc/cmdline` | `crashrestart` present, no `nonmi`, no `nminoreset` |
| no earlier crash loop | `/bin/cat /proc/safe` | `safe=0`, `fails=0` |
| power and person | | on AC, lid open, someone at the machine who looks at the panel and can reach the power button; USB rescue stick at hand |

### Steps

Server: build as in section 1 (one package for both). Then:

```bash
python3 tools/qa/hw_walk/gpu_trial.py --device surface words add intelgpuoff
python3 tools/qa/hw_walk/gpu_trial.py --device surface reboot
```

After the reboot `/proc/intelgpu` says `intelgpu: off`, `/proc/gpu` `owner=kernel`, the desktop is on the panel. Copy
the package and `t_i915` as in section 3 (compare `/bin/shasum`), then on the Surface:

```
/bin/drvctl install /tmp/lkpi-i915                                 # installed lkpi-i915 (manual: ...)
/bin/cp /tmp/lkpi-i915/tgl_dmc_ver2_12.bin /lib/firmware/tgl_dmc_ver2_12.bin
/bin/chmod 755 /var/jarvis/t_i915
/bin/reboot
/bin/drvctl list                                                   # lkpi-i915 ... sig=ok manual tier=compat
/bin/drvctl load lkpi-i915                                         # load lkpi-i915 ok bound=1
```

The module takes the blob from `/lib/firmware/`, not from the `i915/` directory the native driver uses.

Expected klog, in this order: `lkpi: chipset host bridge 8086:9a14, isa bridge 8086:a082`, `lkpi: Intel graphics
stolen memory: <n> MiB at 0x...`, `lkpi: firmware 1 of 2 pinned files served`, `lkpi: display claim for i915 granted`,
`Found TIGERLAKE/... (device ID 9a49) display version 12.00`, `gpu firmware table copied` (no `Failed to find VBIOS tables`),
`Finished loading DMC firmware i915/tgl_dmc_ver2_12.bin (v2.12)`, `lkpi: modeset 2496x1664 ok`,
`lkpi: panel attached`; then `/proc/gpu` `owner=i915` and the desktop on the panel.

Measure: `/var/jarvis/t_i915 0x9a49`, three times. Expected `m5 PASS` (`chipset_id 0x9a49`, `render=1`, `eus` above 0;
note the engine and EU counts) and `m6 PASS`. Then move a window and type: a picture that stops updating while the
bridge still answers is an abort.

### Abort criteria

| seen | do |
|---|---|
| `load lkpi-i915 failed` / `locked` | the Surface restarts itself if the display was claimed; keep the evidence, no `drvctl retry` |
| bridge silent | wait 3 minutes (90 s deadline plus boot). Still silent after 5 minutes: **hold the power button** until it is off, then switch on. The package is manual, the next start does not load it |
| panel black, garbled or frozen, bridge alive | `/bin/reboot` |
| `deadlock:`, `lkpi: BUG`, `GPU HANG`, `store` or `resets` FAIL | stop, keep klog, `/bin/reboot` |
| second failure of any kind | stop the trial, report |

After a hard reset the boot may be a safe boot, which strips the `intelgpu*` words: the native driver is back then.

### Way back (also after success)

```
/bin/drvctl remove lkpi-i915                   # dev mode; first, or the next start loads it again
/bin/reboot
python3 tools/qa/hw_walk/gpu_trial.py --device surface words remove intelgpuoff  # server
/bin/rm /lib/firmware/tgl_dmc_ver2_12.bin /var/jarvis/t_i915
```

Keep `/etc/drvstore.conf` and `/lib/firmware/i915/` as they are.
