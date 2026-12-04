# USB tethering (L-015 / r802)

| function | protocol lib | gate | driver |
|---|---|---|---|
| CDC-ECM | -- (raw Ethernet on bulk) | `tools/usbecm` (QEMU end to end) | `kernel/drv/net/usbnet/usbnet.fi` |
| RNDIS | `lib/usbnet/rndis.fi` (`tools/usbnet/run.sh`) | `tools/usbrndis` (QEMU end to end, word `rndisonly`) | `kernel/drv/net/usbnet/usbnet.fi` (mode 1) + bring-up `rndis_start` in `kernel/usb/usb.fi` |
| CDC-NCM | `lib/usbnet/ncm.fi` (`tools/ncm/run.sh`, 74 checks incl. static wiring) | -- (no NCM model in QEMU; real phone/dongle needed) | `kernel/drv/net/usbnet/usbnet.fi` (mode 2) + bring-up `ncm_start` in `kernel/usb/usb.fi` |
| ASIX AX88179, Realtek RTL8152/8153 | `lib/usbnet/ax88179*.fi`, `rtl8153*.fi` | `tools/usbeth` (emulated chips, see `docs/USB-ETHERNET.md`) | `kernel/drv/net/usbnet/usbnet.fi` (modes 5, 6) + `kernel/drv/net/usbnet/usbvnic.fi` |

RNDIS driver (r811, done):
1. `usb.fi` `wanted`/`driver_for`: class 02/02/ff (QEMU), E0/01/03 (Android) and EF/04/01 -> `DRV_RNDIS`. `configure` walks the
   configurations twice: pass 1 WITHOUT RNDIS (so CDC-ECM wins when the device offers both), pass 2 accepts RNDIS when nothing
   else matched. Kernel word `rndisonly` (M_USBRNDIS) refuses ECM and takes RNDIS at once (test bed of the gate).
2. `rndis_data`: bulk pipes from the DATA interface (union descriptor, else control interface + 1; alt 0 or higher).
3. `rndis_start` on the control pipe (polling GET_ENCAPSULATED_RESPONSE, no notification endpoint): INITIALIZE (host max
   transfer 2048) -> QUERY OID_802_3_PERMANENT_ADDRESS (the MAC) -> SET packet filter (directed|multicast|broadcast) ->
   `usbnet.attach_rndis`. A failure prints `usb: rndis failed step=N`.
4. Data path in `usbnet.fi` (C_MODE = 1): TX `wrap_packet` (44 byte header) on bulk OUT (+ ZLP on a multiple of the packet size);
   RX unpacks every `packet_ok` PACKET_MSG of a transfer (several per transfer possible; the transfer is re-queued after the
   last one; a malformed packet drops the rest of the transfer).
Gate `tools/usbrndis/run.sh`: bound to rndis, MAC from OID query, DHCP lease, ping; control: without the word ECM is taken and
RNDIS never; without usb-net no rndis line.
Android hardening (03.12., after the first real phone froze the machine; cause not yet confirmed on hardware):
1. RX buffer is 16 KiB (`RNDIS_RX_BUF`, 16 KiB-aligned) and INITIALIZE advertises it: Android aggregates up to ~16 KiB per bulk-IN
   transfer, the old 2 KiB buffer cut messages in half. `rndis.rx_walk` walks the aggregate: indications, empty and runt packets are
   skipped, zero padding ends the transfer, a bad length drops the rest (counter kind 3). Fuzzed against a Python reference
   (`tools/usbnet/fuzz.py`, run by `tools/usbnet/run.sh`, 4 mutants must go red).
2. The last frame is copied out BEFORE the transfer is re-queued (the xHC writes into the buffer afterwards).
3. `inet.pump` calls `rx_take`/`tx_frame` with IRQs off and the net lock held; control and bulk waits there used the 400 ms xHCI budget
   (x2 per housekeeping round, x2 per TX with ZLP). Now `xhci.set_wait_ms(100)` around them, housekeeping backs off to 30 s after
   `MISS_MAX` misses, TX is refused for 5 s after two failed transfers (link down), and a timed-out transfer restarts the 16-TRB ring
   (`ep_unstick`) instead of letting later pushes wrap over it. A halted bulk-IN endpoint is reset too.
4. `rndis_exchange` stops at the first control timeout instead of retrying 64 times.
Gates: `tools/usbnet/run.sh` (walker fuzz), `tools/usbrndis/run.sh`, `tools/usbrndis/stress.sh` (ping flood + large download over SLIRP).
NOT done: hot unplug during a transfer, real Android phone test (QEMU usb-net never aggregates), device notification endpoint.
NCM driver (r811, written, UNVERIFIED on hardware):
1. `usb.fi` `wanted`/`driver_for`: class 02/0D -> `DRV_NCM`, accepted only in pass 2 of `configure` (last resort like RNDIS; ECM wins).
2. Data interface = same layout as ECM (class 0A, bulk pipes in alternate setting >= 1): `ecm_data` is reused.
3. `ncm_start`: MAC string -> GET_NTB_PARAMETERS (`params_ok`, NTB16 supported) -> SET_NTB_INPUT_SIZE 2048 (= RX buffer; a refusal is
   tolerated, the xHC truncates a longer NTB) -> SET_INTERFACE data alt -> `usbnet.attach_ncm` (div/rem/align/outmax of the device).
   A failure prints `usb: ncm failed step=N` (1 MAC, 2 parameters, 4 interface, 5 attach).
4. `usbnet.fi` mode 2: TX = one NTB16 per frame (`wrap_frame`, cap min(2048, dwNtbOutMaxSize), sequence counter), ZLP on a multiple of
   the packet size; RX = `ntb_ok`, then every datagram of the NTB in turn (`ncm_next`); the transfer is re-queued after the last one,
   after the copy. Bad entries are skipped and counted.
NOT done: NTB32, CRC mode, SET_NET_ADDRESS, notification endpoint (link assumed up), hot unplug. Regression: tools/usbecm 8/0,
tools/usbrndis 12/0 with the NCM code in the kernel.
