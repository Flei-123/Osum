# First load of i915 on the HP (8086:5916, Kaby Lake)

Roadmap r1974 / r1924 / r1925 (GPU-PLAN section 16, rungs M5 and M6). Run only after the device approval; nothing
here publishes anything.

## What protects the machine

| failure | what happens | proven in QEMU (`tools/bindrescue/run.sh`) |
|---|---|---|
| package installed, not loaded | never binds by itself (`bind=manual`), a reboot is always clean | yes |
| probe is slow but healthy (over 10 s, under the bind deadline) | nothing: no restart, the driver binds | yes (`slow`, 15 s) |
| probe never returns (CPU alive) | bind deadline, 45 s on the HP (three quarters of the armed 60 s TCO watchdog, which a bind on CPU 0 starves; 90 s without watchdog; boot word `nmibind=<s>`), checked from the profiling NMI because a `drvctl load` runs with interrupts off (the 30 s abort of `ldr/modcall` needs the tick): restart, report `bind` | yes (`hang` with `nmibind=30`; `watchdog` on q35 with `wdt=36`) |
| CPU stops dead | hard-lockup detector of another CPU after 10 s: restart, report (TCO watchdog behind it) | hard-lockup yes, TCO: `tools/wdt` |
| probe fails after taking the display over | package locked, restart after 5 s | yes (scanout moved away on standard VGA) |
| next start | package `locked`, firmware picture, bridge helper signs in | yes |
| `/bin/drvctl retry lkpi-i915` on a locked package | unlocks **and loads at once** (`kernel/bus/drvstore.fi` `retry_locked`): run it only while someone looks at the panel, like a load | - |
| probe succeeds, picture wrong or black | **not detected**: `/bin/reboot` over the bridge; the package stays unloaded | - |

Not proven anywhere: the real i915 on real silicon, and a GPU hang that stalls the whole bus (the TCO watchdog is
the last line then). A person should be at the HP and look at the panel: a bridge screenshot reads the compositor's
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
    /root/jarvis/bin/heavy bash compat/linuxkpi/i915pkg.sh <out>
python3 tools/drvstore/mkpkg.py check <out>/lkpi-i915 --seed "$OSUM_MODULE_SEED"      # OK
grep -E '^(bind|tier|match)=' <out>/lkpi-i915/driver.inf    # manual, compat, pci 8086:5916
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

Copy `driver.inf`, `driver.inf.sig`, `linuxkpi.omod`, `i915_drv.omod`, `kbl_dmc_ver1_04.bin` to `/tmp/lkpi-i915/` and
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

Expected klog, in this order: `lkpi: display claim for i915 granted`, `lkpi: firmware 1 of 1 pinned files served`,
`Found KABYLAKE/ULT (device ID 5916)`, `lkpi: modeset <w>x<h> ok`, `lkpi: kms backend registered`; then `/proc/gpu`
`owner=i915` and the desktop on the panel.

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
/bin/reboot                                    # the manual package does not load again
python3 tools/qa/hw_walk/gpu_trial.py --device hp words remove intelgpuoff        # server
/bin/drvctl remove lkpi-i915                   # dev mode
/bin/rm /lib/firmware/kbl_dmc_ver1_04.bin /var/jarvis/t_i915
/bin/sh -c "test -f /var/jarvis/drvstore.conf.old && /bin/cp /var/jarvis/drvstore.conf.old /etc/drvstore.conf || /bin/rm /etc/drvstore.conf"
```

## Evidence to keep

`/bin/klog` (and `/var/log/klog*`), `/proc/gpu`, `/proc/intelgpu`, `/proc/cmdline`, `/proc/drivers`, `/bin/drvctl
list`, after any restart `/bin/ls /var/crash` and the newest `*-hang.txt` in it, the `t_i915` output.
