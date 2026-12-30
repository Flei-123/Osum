# net/wlan/iwl

Native driver for the Intel 8265 family: finds the card, loads its firmware and carries commands and frames. What the
commands say is in `lib/wlan`; `kernel/net/wlan_auto.fi` joins, `wlan_recover.fi` loads a card again whose firmware died.

- `iwl.fi`: entry, probes the cards and runs the firmware stage. `iwl_fwfile.fi` reads and checks the firmware file,
  `iwl_boot8000.fi` starts family 8000 (INIT image, then runtime image), `iwl_ctxboot.fi` starts AX2xx through the
  context info, `iwl_image.fi` copies sections, `iwl_alivewait.fi` waits for ALIVE.
- `iwl_held.fi`: the card that stays up after the firmware stage, `iwl_cq.fi` its queues, `iwl_xport.fi` the transport for `lib/wlan`.
- `iwl_dma.fi`: DMA memory, one block per purpose. Loading the card again uses the same block: `frame_run` directly in this
  folder is a leak.
- `iwl_quirks.fi`: boot words and knobs as bits. `iwl_bootdiag.fi`: what `/proc/wlan` and the log say about a failed start.
- `iwl_msi.fi`, `iwl_irqpci.fi`, `iwl_pcipm.fi`, `iwl_retry.fi`, `iwl_rxexp.fi`, `iwl_heldcaps.fi`, `iwl_heldmac.fi`, `iwl_dbg.fi`: helpers.
- Gates: iwlfh, iwlfwtest, wlan, wlan-auto, wlan-rejoin, wlan-ax201, wlan-fh8000, wlan-fh7000, rfkillwatch (manifest: tools/qa/gates.tsv)
- Parent layout: kernel/README.md
