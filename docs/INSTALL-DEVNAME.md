# Install stick, dual boot and device name

- One raw image: `orientos-usb.img`. Write it with Rufus (DD Image mode) or balenaEtcher, boot it in UEFI mode, install beside Windows (the installer shrinks the NTFS partition).
- No hybrid `.iso`: Rufus and Etcher write `.img` byte for byte, the image already carries an ESP and boots by UEFI. An ISO would add El Torito plus a second boot path for no gain.
- Installer field `Device name`: prefilled with `OrientOS-<8 hex>` from the hardware, letters, digits and `-`, 1..31 characters, no leading or trailing `-`. Written to `/etc/hostname` of the installed system.
- Name resolution (`lib/devname/devid.fi`): `/etc/hostname` if valid, else `OrientOS-<8 hex>` on an installed system (`/etc/installed`), else `USB-<8 hex>` on the live stick. `<8 hex>` is FNV-1a over the non-blank identity values of `/proc/hwid` (system manufacturer, product, serial, board serial, uuid, nvme serial; the MAC if none exist).
- `jarvisd` sends `hostname=<name>` in its `info` word on every connect and prints `jarvisd: device name <name>` to the console. The bridge server stores it as `info.hostname`; the pairing page suggests it as the device name.
- The installer removes `/etc/jarvis/device.key` and `/var/jarvis/pairing-ok` from the root it copies, so the installed system pairs as a new device and keeps its own name. The stick gets them back afterwards.
- Change the name later: `devname set NAME` (takes effect at the next bridge connect). `devname` prints the effective name, `devname suggest` the hardware based proposal, `devname check NAME` validates.
- Gate: `tools/devname/run.sh` (live name, install with shrink, disk inspection, counter-check without name, Windows data intact, disk boot).
