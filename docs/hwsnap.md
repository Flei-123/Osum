# hwsnap

Offline diagnostic snapshot for machines without network.

Run in a terminal of the live system: `sh /bin/hwsnap` (takes about 25 s).

Writes `/var/jarvis/hwsnap.txt`: version, cmdline, hwid, cpus, clock, meminfo, stat, interrupts, schedstat, sysmon, thermal, battery, pci, pcie, usb, usbsum, inputdevs, inputdiag, touchev, hiddesc, hotkeys, acpi (HID list, SCI counters), drivers, net, pressure, softirqs, lspci, ps (twice, 20 s apart), klog.

Prints a digest to the screen (xHCI state, i2c controllers, PS/2 and I2C input counters, SCI storm counters, AMD and i2c-hid ACPI IDs). Photograph the digest.

The stick root is OFS: the full file is readable later over the bridge or from another OrientOS machine, not from Windows.
