# tools/hwid

- `ovmf.sh` — gate `hwidovmf`: OVMF boot with a QEMU `-smbios` identity; `/proc/hwid` data (`hwid` word dump)
  must show manufacturer/product/serial/UUID via osboot's ` smbios=<hex>` word (`boot/uefi/smbios.fi`,
  `kernel/diag/hwid.fi from_loader`). Counter-proof: osboot from an older ref shows nothing.
