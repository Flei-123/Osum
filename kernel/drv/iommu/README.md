# kernel/drv/iommu — Intel VT-d DMA remapping

Purpose: translate and fence device DMA so drivers can later run outside the kernel
(docs/DRIVER-ARCHITECTURE.md D5/D6/D7). Off unless the boot word `iommu` is given.

- `vtd.fi` — entry (`stage`, called from `init/stage_bus.fi` right after the PCI scan), domains,
  context entries, `grant`/`revoke` (installed into `mm/dma.fi`), `/proc/dmar` status lines.
- `vtdunit.fi` — one remapping unit: capability checks, root pointer, queued invalidation on, TE on/off.
- `vtdqi.fi` — invalidation queue (context/IOTLB, synchronous via invalidation-wait).
- `vtdslpt.fi` — second-level page tables (3 or 4 levels by SAGAW, 4 KiB leaves).
- `vtdfault.fi` — fault record polling (counter + last BDF/address/reason/type).
- `vtdmem.fi` — table pages and cache-line flushes (units without ECAP.C do not snoop).
- `vtdregs.fi` — register offsets and bit constants.
- `vtdtest.fi` — QEMU self-test with the `edu` device (words `iommutest`, `iommutestopen`).

Model: the unit that covers all PCI functions (include_all of segment 0, or the only unit)
translates; dedicated units (the Surface GPU unit) are left alone so the GPU RMRR stays valid.
Every PCI function gets a context entry: pass-through by default, an own domain when
`policy_isolates()` selects it. A domain maps only what its driver granted through `mm/dma.fi`
(IOVA == physical address). Not done yet: interrupt remapping, fault interrupt, RMRR mapping
for isolated devices, refcounted overlapping `dma.map` ranges, scope parsing for several units.

Gate: `tools/iommu/run.sh` (QEMU q35 + intel-iommu + edu, with counter-proof). Parser gate: `tools/dmar/run.sh`.
