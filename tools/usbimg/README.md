# tools/usbimg

Builds the stick image (`build.sh`) and checks it.

- `build.sh`: kernel, root image, ESP, BIOS stage. The loader is osboot only; the stick holds no Limine file.
- Boot menu (osboot.cfg grammar): `bootmenu.sh` assembles it from `menu.template.cfg` through `profilemenu.py` (test/public), `release_filter.py` (public, rules in `devparts.conf`), `diagentries.py` (test) and `rootmode.py`. The root image's `/boot/osboot.cfg` (copied by the installer onto the target disk) is the same menu cut down by `diskmenu.py`: no `module` lines, no `modfs`, no installer/RAM-root/live entries, because the installed ESP carries no `root.img`. Shared parser: `../bootloader/menucfg.py`.
- Checks: `run.sh` (layout incl. "no Limine file"), `live.sh`, `pubcheck.py`, `../cleanimage/run.sh`. `oneentry.py` cuts one menu entry out of a stick's osboot.cfg for boot probes.
- Profiles: `test` (default, internal gate account from `testaccount.conf`), `universal` (the one standard image: root, no account, jarvisd; `IMAGE_ID=universal` selects it), `public` (download). See docs/LIVE-STICK.md.

Firmware helpers: `btfw.sh` / `btfw.tsv` (pinned Intel Bluetooth blobs) and `wlanfw.sh` (pinned WLAN 8265 blob + licence) print `dst=src` image arguments from the cache in `/root/fw-cache`. `build.sh` embeds them in the stick; `tools/ota/stage-firmware.sh` stages the same files into the OTA dev feed (gate `otaextras`).

`dmcfw.sh` prints the pinned Tiger Lake display DMC firmware (`tgl_dmc_ver2_12.bin`, cache `/root/fw-cache`, source linux-firmware `i915/`) and Intel's licence (`licenses/texts/intel-i915-LICENSE.txt`) as `dst=src` arguments below `/lib/firmware/i915/`; only the OTA feed carries it so far (`tools/ota/stage-firmware.sh`), the stick builder does not.
