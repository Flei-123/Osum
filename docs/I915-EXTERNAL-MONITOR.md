# External monitor on i915: what works and how to test it on the device

State 02.01.2027. Mirroring ran on the Surface (build 137d1b1c): the monitor showed the live picture, the built-in panel
froze (panel self refresh stayed on after the mirror commit). The fix is host tested only (gate `kmsclient`).

## What the code does

- i915 gets the VBT (copy of the firmware's OpRegion), so it creates the Type-C outputs.
- A connected monitor **mirrors** the built-in panel: same buffer, scaled by the CRTC's plane scaler, aspect ratio kept.
  While mirroring the pointer is painted into the picture (no hardware cursor).
- Where the hardware refuses the scaled plane, the monitor shows a four-colour test card instead.
- Plugging and unplugging at run time sets the outputs up again.
- Not there yet: extending the desktop, per-output scaling, `/sys/class/drm` connectors and uevents.

## Test (HP first, then Surface)

The change needs a new kernel **and** a new `lkpi-i915` package from the same build (new kernel symbol).
Before testing, compare `/bin/shasum /lib/drivers/lkpi-i915/*.omod` with the `sysfile driverpkg` lines of the feed: a client
older than those lines leaves the old driver behind. `ota system search` reports such files, `ota system apply` (and the
periodic check) renews them; they load at the next boot.

Way back, set up before the first boot with a new driver: keep a copy of `/lib/drivers/lkpi-i915` outside that folder.
With a dark panel, copy it back over ssh or the remote helper and reboot.

1. Boot with the monitor unplugged. The panel must look as before (size, brightness keys/slider, lid).
2. Plug the monitor. Read the log: `/bin/grep lkpi: /proc/klog`.
3. Expected:
   - `gpu firmware table copied` and no `Failed to find VBIOS tables`
   - `lkpi: connector DP-1 connected, edid "...", mode WxH` (the port name may differ)
   - `lkpi: connector DP-1 mirrors the screen, ...`
   - the built-in panel keeps updating (clock, pointer), with the monitor plugged at boot and after plugging it later
4. Unplug, plug again; then boot once with the monitor already plugged.

| Log line | Meaning |
|---|---|
| only `eDP-1`, no `DP-`/`HDMI-` line at all | the VBT names no external port, or it was not read |
| `connector DP-1 disconnected` with a monitor plugged | no hot-plug signal: cable/adapter, or the Type-C firmware did not switch to DP alt mode |
| `no picture: no usable mode` | EDID could not be read |
| `mirroring refused (N)` | scaler or bandwidth limit; the test card should be visible |

Abort and reboot to the previous system if the panel stays dark, flickers, or the brightness no longer changes.

## Extending the desktop: what is missing

Today the kernel's multi-head model has one source, virtio-gpu (`ui/wm/headsync.fi` reads `vgpu.ext_*`), and a Linux
display driver can only hand over one panel surface (`k_panel_attach`). One way for both, in this order:

1. A head provider interface in the kernel (count, rectangle in the desktop, name); virtio-gpu becomes one provider and
   `headsync` reads only the interface.
2. The panel ABI gains head rectangles. The i915 client allocates one buffer over all outputs and gives every CRTC its
   part through `drm_mode_set.x/y`, each output in its native mode; `settle()` in `kms_client.c` stays the last step.
3. Hotplug changes the buffer size: the kernel needs a panel replace at run time, and windows on a removed head move back.
4. Settings and Win+P then work through `displaymode`, which already hides the switch below two heads. Mirroring stays
   the plane-scaled path of `kms_mirror.c`.
5. The cursor plane has to follow the head under the pointer (today: screen CRTC only).
