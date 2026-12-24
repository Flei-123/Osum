# kernel/devmodel

The ONE device model of the kernel. `/sys`, `NETLINK_KOBJECT_UEVENT` and `/run/udev` are all generated from it;
there are no hand-written per-class trees.

- `devsync.fi`: the only place that knows where devices come from (PCI, USB, net, disks, DRM, sound, power,
  backlight, hwmon, DMI, input). Reconciles and announces. Callers: boot (`init/bootroot.fi`), USB hotplug
  (`usb/usb/usbbind.fi`), uinput (`sys/sysinput.fi`), idle loop.
- `devreg.fi`: the registry; a record yields its /sys directory, class/bus/dev links and udev database file.
- `devtree.fi`: node pool behind /sys and /run/udev (view: `fs/procfs/pfsysdev.fi`).
- `devattr*.fi`: files and properties per subsystem. A new class = a source in `devsync` + its files here.
- `devuevent.fi`: kernel (group 1) and udevd-format (group 2, what libudev monitors read) messages.
- `devtext.fi`: buffer writer.

Links and `.`/`..` below `/sys` are resolved in `fs/pseudopath.fi` before the file systems see a path.

Lock: the model is guarded by `L_PROC`, the lock the procfs renderers hold.
Gate: `bash tools/devmodel/run.sh`.
