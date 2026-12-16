# kernel/drv/net

Ethernet and Wi-Fi drivers, one `<chip>.fi` plus a `<chip>_class.fi` operation table registered in `ethreg.fi`.

- `r8169.fi` RTL8139C+/8169/8168/8125 rings and start-up; `r8169_chip.fi` MAC generation (TxConfig XID) decode.
- Gates: `tools/classes` (QEMU RTL8139 path), `tools/hwnet`. Real-hardware chip line: `docs/hwsnap.md`.
