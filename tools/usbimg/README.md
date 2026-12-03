# tools/usbimg

Builds the stick image (`build.sh`) and checks it.

- `build.sh`: kernel, root image, ESP, BIOS stage. The loader is osboot only; the stick holds no Limine file.
- Boot menu (osboot.cfg grammar): `bootmenu.sh` assembles it from `menu.template.cfg` through `profilemenu.py` (personal/public), `release_filter.py` (public, rules in `devparts.conf`), `diagentries.py` (personal) and `rootmode.py`. Shared parser: `../bootloader/menucfg.py`.
- Checks: `run.sh` (layout incl. "no Limine file"), `live.sh`, `pubcheck.py`, `../cleanimage/run.sh`. `oneentry.py` cuts one menu entry out of a stick's osboot.cfg for boot probes.
