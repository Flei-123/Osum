# dmarrel

Gate for the VT-d hand-over. Firmware with pre-boot DMA protection can leave translation on without
mappings for the xHCI; `kernel/acpi/dmarctl.fi` turns it off (interrupt remapping is kept).

- Entry: `tools/dmarrel/run.sh [kernel.img]` (via `tools/qa/gates.sh --only dmarrel`).
- Boots a script kernel on q35 + intel-iommu + qemu-xhci + usb-storage in three cases:
  `dmarsim` (hand-over simulated, release must work), `dmarsim dmarkeep` (counter-proof: stick invisible),
  and a plain boot (no translation messages, stick found).
- Test-only boot words live in `kernel/lib/modes/words_dma.fi`.
