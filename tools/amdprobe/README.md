# tools/amdprobe — live probe and power experiments for the Renoir-family iGPU (no reflash)

Purpose: find out whether the driverless AMD iGPU (Lenovo 21DL: 1002:15e7) explains the ~25 W that the package RAPL
does not see, and try the smallest safe SMU message to lower it. Background, Linux source references and the
decision table: `docs/gpu/AMD-RENOIR-POWER.md`. Everything here is UNTESTED on a device (it was offline when written);
the gate runs the real compiled modules against a fake SMU.

## Packages (all built by `build.sh`, release-signed)
| package | match | rights | what it does |
|---|---|---|---|
| `amdpci` | 1002:1637, 1022:15e2, 1022:15df | pci-cfg | config snapshot of the sibling functions: D-state, PCIe link, BARs |
| `amdprobe` | 1002:15e7 | pci-cfg,mmio | read-only: ids/PM state, SMU mailbox state, GFXOFF status, die temperature, SMU version, GFXCLK/FCLK + limits |
| `amdpwr-<action>` | 1002:15e7 | pci-cfg,mmio | WRITE: one action per package (`actions.tsv`): gfxlow, gfxauto, vcnjpeg, vcnup, gfxoff, gfxon |

Rules that matter on the device:
- Load `amdpci` BEFORE `amdprobe`/`amdpwr-*`: their mmio right makes the kernel force D0 on the iGPU (`bind_pci`, `drvstore.fi`).
- Only ONE iGPU package may be installed at a time (`amdprobe` and every `amdpwr-*` match the same id; the kernel binds the
  best match only). `drvctl unload` + `drvctl remove` the previous one first.
- `drvctl remove` every package when done: an installed package is bound again at the next boot (the write packages refuse
  to act in the first 120 s after boot, `amdpower` prints `Z boot=1`, but do not rely on that).
- A write package sends only allow-listed messages (`module/store/amdlib/smucmd.fi`), logs each BEFORE it is sent,
  and gives up after 100 ms per message. A hang still means: power-cycle, then read the serial log.

## Build (server)
```
bash tools/amdprobe/build.sh /srv/store/belege/amd1
```
Prints one line per package with its undefined symbols (must be the module API only). Files per package:
`driver.inf`, `driver.inf.sig`, `<package>.omod` under `/srv/store/belege/amd1/<package>/`. Delete the directory afterwards.

## Run on the device (full paths, no pipes, no loops, no redirection)
Install and load one package, e.g. `amdpci` (repeat the three `fetch` lines with the package name):
```
/bin/mkdir /tmp/ap
/bin/mkdir /tmp/ap/amdpci
/bin/fetch -o /tmp/ap/amdpci/driver.inf https://store.fleitec.com/belege/amd1/amdpci/driver.inf
/bin/fetch -o /tmp/ap/amdpci/driver.inf.sig https://store.fleitec.com/belege/amd1/amdpci/driver.inf.sig
/bin/fetch -o /tmp/ap/amdpci/amdpci.omod https://store.fleitec.com/belege/amd1/amdpci/amdpci.omod
/bin/drvctl install /tmp/ap/amdpci
/bin/drvctl load amdpci
/bin/grep amdpci /proc/klog
```
(`fetch` does not overwrite: a changed package needs a new directory name. Compare `fetch: bodysha` with `sha256sum` on the server.)
Before the first load check `/bin/cat /proc/drivers` (1002:15e7 must be `unclaimed`) and `/bin/cat /proc/gpu`.

## Measurement sequence
1. Adapter unplugged, panel brightness as it is, 3 minutes idle. Read `/bin/cat /proc/battery` three times 30 s apart:
   `rate` (mW) is the system power. Optional: `pwrprobe` (`tools/pwrprobe/README.md`) for the package RAPL.
2. `amdpci` (read-only), then `/bin/grep amdpci /proc/klog`. Then `/bin/drvctl unload amdpci`, `/bin/drvctl remove amdpci`.
3. `amdprobe`, then `/bin/grep amdprobe /proc/klog`. Save the klog lines to a file on the server and run
   `python3 -I tools/amdprobe/report.py <klog.txt>`. It prints the SMU firmware, GFXCLK against its limits,
   GFXOFF status and a verdict line. `drvctl unload` + `remove` it.
4. If the report says "GFXCLK is at its maximum at idle": install and load `amdpwr-gfxlow`, read
   `/bin/grep amdpower /proc/klog` (the report shows each message and its response), wait 3 minutes, read `rate` again three times.
   Undo with `amdpwr-gfxauto` (remove `amdpwr-gfxlow` first). No change in `rate` => the GFX DPM is not the cause.
5. `amdpwr-vcnjpeg` / `amdpwr-gfxoff` only if you want the full table; expect no effect (see the doc, section 4). Undo packages: `vcnup`, `gfxon`.
6. Write the numbers (rate before/after, GFXCLK, GFXOFF status, SMU firmware) into the roadmap item of the live test.

## Klog lines
`<prefix> <tag> key=hex ...`, prefix `amdpci` / `amdprobe` / `amdpower`. Tags: `I` ids, `P` command + PM state (`pm` bits 1:0 =
D-state), `L` PCIe link, `B` BAR, `M` register BAR mapping (`rc` 0 = ok), `R`/`D` SMU / display mailbox, `G` GFXOFF
status (`go` bits 2:1) + PWR status + die temperature, `Q` query (`m` message, `rsp` response, `val` reply),
`N` action, `S` message about to be sent, `A` its answer, `Z` result (`res` 001 = OK, 0x1xx = local error, see `report.py`).

## Tests
Gate `amdprobe` (`run.sh`, host only): signed packages and exact undefined symbols, rights/match lines, the probe contains
no write-module code (symbol check plus a mutant), a checked add links osum_panic (counter-proof), fake-hardware scenarios
per module (`hosttest/`: busy, all-ones, wrong layout, no thermal block, silent SMU, rejected, failing, wrong device,
boot guard, GFXOFF stuck) asserting the exact message list and that no register outside the mailbox is written, forbidden messages
(PowerUpGfx, resets, DRAM address, tables) stay refused, and `report.py` on `sample-klog-synthetic.txt` (synthetic,
NOT a device log). Known limit: the fake SMU follows the Linux headers, so it cannot tell whether Barcelo's firmware does.
