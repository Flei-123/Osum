# Wired NIC coverage

Each driver is one `EthOps` table (`kernel/drv/net/<chip>_class.fi`) registered in `ethreg.ops_for`. `netdev.driver_for(ven, dev, rev)` decides the kind. Gate: `tools/classes/run.sh` (bind, ping, `noclass`/`badclass` counter-proofs) and `tools/classes/throughput.sh` (DHCP + 64 MiB HTTP transfer, sha256 check, KiB/s).

| Family | PCI / USB ids | File | Tested |
|---|---|---|---|
| Intel 8254x (82540EM, 82545EM, 82574L e1000e) | 8086:100E 100F 1015 1026 1028 10D3 | `e1000.fi` | QEMU `e1000`, `e1000e` |
| Intel ICH/PCH (I217, I218, I219) | 8086:153A..15E3, 0D4E/0D4F | `e1000.fi` (PCH branch) | HP silicon |
| Realtek RTL8139C+ | 10EC:8139 (rev >= 0x20) | `r8169.fi` | QEMU `rtl8139` (bulk RX stalls, see roadmap) |
| Realtek RTL8168/8169/8101/8136 | 10EC:8168 8169 8161 8167 8136 | `r8169.fi` | datasheet only |
| Realtek RTL8125/8126, Killer E3000 | 10EC:8125 8126 3000 | `r8169.fi` (VAR_8125) | source only, no silicon |
| virtio-net | 1AF4:1000 1041 | `virtio.fi` | QEMU |
| AMD PCnet-PCI II / PCnet-FAST III (VirtualBox legacy) | 1022:2000 | `pcnet.fi` | QEMU `pcnet` |
| USB CDC-ECM / NCM / RNDIS, CH336, AX88772, AX88179, RTL8153 | class 02 / vendor ids in `usbnet.fi` | `usbnet.fi` | QEMU `usb-net`; others unverified on silicon |
| Intel WLAN 8265 | 8086:24FD | `iwl.fi` | HP silicon |

## Recognized but not driven

`netdev.reason_for` prints why: Intel I225/I226 (igc), I210/I211/I350/82576 (igb), Realtek RTL8139 before C+, Broadcom, Atheros, Aquantia, Marvell. No QEMU model exists for igc; QEMU 7.2 has no `igb` (added in 8.0).

## Missing

VMware vmxnet3 (QEMU `vmxnet3` exists, needs the shared-area layout from the VMware header), DEC tulip 21140/21143 (Hyper-V legacy adapter, QEMU `tulip`), Intel igb/igc, Realtek RTL8152 as a separate USB chip file.

## PCnet notes

16-bit WIO register access (RAP 0x12, RDP 0x10, RESET 0x14, BDP 0x16), BCR20 software style 2 (32-bit structures), 64-slot rings, init block and rings must sit below 4 GiB (init fails otherwise), TDMD kick per frame, link reported up while the chip runs.
