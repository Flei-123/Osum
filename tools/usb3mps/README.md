# usb3mps

Gate for the SuperSpeed EP0 max packet size. A USB 3 device reports
`bMaxPacketSize0 = 9`, an exponent meaning 512 bytes; treating it as 9 bytes
made the device descriptor read time out on the Dell (Intel Lynx Point xHC).

- Entry: `tools/usb3mps/run.sh [kernel.img]` (via `tools/qa/gates.sh --only usb3mps`).
- Boots a script kernel with qemu-xhci + usb-storage (SuperSpeed) + usb-kbd (high-speed) and
  checks the `usb: port=... mps0=` serial lines.
- Code under test: `usbdev.mps0_from_desc`, `usbbind.describe`.
