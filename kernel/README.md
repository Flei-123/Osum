# kernel/

Osum kernel sources (Firn). Each top-level folder is one subsystem core or one platform layer. Hardware drivers live under `drv/`, never next to a subsystem core.

## Layout rules

- `<subsystem>/` (block, usb, net, fs, mm, sched, sys, ...) = the core: classes, registries, stack. No chip-specific code.
- `drv/<subsystem>/<driver>/` = one driver (or one tightly coupled family) per folder, with its `*_class.fi` table next to it. Subsystem-wide helpers of a driver family stay in `drv/<subsystem>/`.
- A folder has a `README.md` (purpose, entry file, gates). A file does one job and stays under about 400 lines.
- Import path = file path without `.fi`, relative to `kernel/` (`import drv.snd.hda.hda.hda`). The qualifier is the file name (`hda.start()`).
- File names, identifiers and strings are English (`tools/english/count.py` must stay 0).
- Boot words and settings are registered in one table each, never ad hoc.

## Driver tree (`drv/`)

| Folder | Content |
|---|---|
| `snd/{hda,ac97}` + core files | audio drivers, mixer/audio core stays in `snd/` |
| `net/{e1000,r8169,virtio,usbnet}` | Ethernet and USB network drivers |
| `net/wlan/{iwl,testbed}` | Wi-Fi driver and its test bed |
| `gpu/{vgpu,vmsvga,intel}` | display drivers |
| `wdt/tco`, `con/uart` | watchdog chip layer, serial endpoints |
| `blk`, `hid`, `usb`, `bt` | not yet split per driver (see Waves) |

## Waves

Plan and status: `docs/KERNEL-LAYOUT.md`. File moves use `tools/structure/movemods.py` with a TSV in `tools/structure/moves/` (git mv plus import and path rewrite in one pass).
