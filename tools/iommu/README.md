# tools/iommu

QEMU gate for the VT-d driver (`kernel/drv/iommu/`). Boots q35 with `-device intel-iommu` and the
`edu` DMA device in three variants: isolated (`iommu iommutest`), counter-proof pass-through
(`iommu iommutestopen`) and no word. Run through `bin/heavy bash tools/iommu/run.sh` (~1 min).
