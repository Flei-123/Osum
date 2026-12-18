# lib/thc — Intel Touch Host Controller protocol (no hardware access of its own)

Register map, DMA rings and IPTS report decoding for the Intel THC in "legacy" mode
(Surface Laptop 4 touchscreen and pen, PCI `8086:a0d0`). Sources: quo/ithc-linux (registers,
SPI command, PRD/ring protocol) and linux-surface/iptsd (HID descriptor usages, IPTS frames,
stylus samples). The code only touches the memory it is given, so the same files run in the
store module and in the host oracle.

| File | Job |
|---|---|
| `thcmem.fi` | little-endian loads/stores on plain memory |
| `thcregs.fi` | register offsets and bits, bounded `wait8/wait32`, LTR/SPI encoders, THC PCI ids |
| `thccfg.fi` | decoder for the 64-byte device config the touch IC returns (`$TIC`), touch enable word |
| `thcdma.fi` | PRD tables, RX ring head/tail arithmetic, RX frame check, TX message encoding |
| `thcinit.fi` | bring-up sequence (quiesce, LTR, reset, config over SPI), RX/TX ring register setup, ring head/tail/ack and error-flag helpers |
| `thchid.fi` | HID report descriptor scan: touch data (every id, up to 8) / mode switch / metadata report ids |
| `thcpoll.fi` | poll-rate policy (8 ms active, 40 ms after 250 silent polls), pure functions |
| `thcsim.fi` | synthetic descriptor + IPTS pen report for the QEMU sim mode of the module |
| `thcipts.fi` | IPTS HID frames -> stylus (MPP 1.0 and 1.51) samples -> drvinput pen events (frame walking: `lib/ipts/iptsframe.fi`) |

Callers: `module/store/intelthc.fi` + `module/store/thcmod/log.fi` (signed store package, built by `tools/thc/build.sh`).
Tests: `bash tools/thc/run.sh host` (seconds, host only) and `bash tools/thc/run.sh` (adds package + QEMU).

Fingers: in multi-touch mode the IC sends a capacitive heatmap; `lib/ipts` turns it into contacts and the module
(`module/store/thcmod/fingers.fi`) hands them to `k_input_touch`. Single-touch mode (standard HID digitizer report,
mode report value 0) is not decoded.

RX channel: the touch IC delivers on DMA channel 1 (`thcregs.RX_CHANNEL_DATA`, block at `0x1200`), like ithc-linux (rx1 on, rx0 off). Only the reset-time `RX_INIT` bit and the READY wait use channel 0.
