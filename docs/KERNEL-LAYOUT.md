# Kernel layout and cleanup waves

Target tree and rules: `kernel/README.md`. Decision: the driver root stays `kernel/drv` (short, referenced by gates and layer rules); only the inside is split per driver.

## Waves

| Wave | Content | Status |
|---|---|---|
| a1 | snd, net, gpu, wdt, con moved into `drv/<subsystem>/<driver>/` (`tools/structure/moves/wave-a-drivers.tsv`) | done |
| a2 | `drv/{blk,hid,usb,bt}`, `block/` class/driver split, `usb/` core vs host drivers | waits for the Dell installer, Surface init and Linux-compare branches to land in main |
| b | German file names and identifiers (`block/wechsel.fi`, `*-aus.fi`, `ui/kguiwire-off.fi`) | open |
| c | boot words: one registry table, collision gate, ad-hoc count 0 | open |
| d | split files over 400 lines, drivers first (blk.fi, i2chid.fi, hda.fi, xhci.fi, inet.fi, usbbind.fi, hidin.fi) | open |
| e | merge duplicate clusters | open |
| kgui | move the ~34000 GUI lines out of the kernel (kernel/ui, kgui) | stage 1 done (dead items removed, inventory in `kernel/ui/README.md`); stages 2-9 are roadmap items r1506-r1513 |

## Procedure per wave

1. Branch from main, write the moves TSV, run `python3 tools/structure/movemods.py <tsv>`.
2. Fix glob references the rewrite cannot see (`grep -rn 'drv/<sub>/<prefix>\*'`).
3. `tools/buildall/run.sh`, kernel build size compare (`tools/build-kernel.sh out.mb --stufe 0 --product` on main and branch), `tools/qa/gates.sh --changed --level quick --run`.
4. Red gates are compared against origin/main before they count.
