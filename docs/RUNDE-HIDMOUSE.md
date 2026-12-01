# ROUND HIDMOUSE: composite USB receivers

- Symptom (HP, 01.12.2026): wireless USB mouse dongle moves the pointer only horizontally, wired mice misbehave.
- Dongle was not plugged in during the work, real descriptors not captured. Read them with `cat /proc/hiddesc` (now also lists `hidboot` lines for devices that fell back to boot protocol, with rdlen/rdfail) and `cat /proc/usb`.
- Found: a USB device was bound to ONE HID interface only (rank: boot keyboard > boot mouse). A receiver with a boot-keyboard interface in front of the mouse interface (Logitech Unifying/Bolt/Lightspeed style: kbd, mouse, HID++) lost its mouse; reports were never armed.
- Fix: `usbdev.find_sibling` picks the second boot HID interface, `endpoints` opens both interrupt endpoints in one Configure Endpoint, `usbbind.bind_sibling` binds it as its own device record (`D_SIBOF`). Control traffic of both interfaces runs before any endpoint is armed and LED updates are held (`hold_arm`/`release_arm`), otherwise a foreign control completion corrupts the sibling's descriptor read.
- Parser (hidrep/hidin) already honours report IDs, logical ranges, arbitrary bit sizes; the gate now proves it with real-world descriptors.
- Gate: `bash tools/hidparse/run.sh` (new cases rid12 mouse16 hires unifying gaming, host-only `tools/hidparse/offline.py` with boot-layout counter-proof). Before the fix `unifying` failed 5 checks (0 pointer packets), after: all green.
