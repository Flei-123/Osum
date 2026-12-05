# Stick layout: who needs which copy of the root

| Copy | Where | Needed by | On the stick |
|---|---|---|---|
| Root file system | partition 2 `OSUM-ROOT` | default entry (`ROOT_FROM_PART=1`): kernel mounts it, idle RAM ~86 MB; installer source `--source`; `tools/usbimg/stickroot.py` for gates | yes |
| `root.img.gz` | ESP | RAM-root entry `(RAM root)` for machines whose kernel cannot read the stick (EHCI-only): osboot UEFI `fsys.load_module` and osboot BIOS `fsys.load_module` gunzip it into RAM | yes |
| `root.img` raw | ESP | Limine-only boots of the RAM-root entry (Limine cannot gunzip), `ROOT_FROM_PART=0` builds (`tools/bootloader/lib.sh`) | no (only `ROOT_RAW_ON_ESP_FORCE=1` or `ROOT_FROM_PART=0`) |
| `/boot/osum.mb` inside the root | partition 2 | installer when booted without any medium (QEMU `-kernel`); a real stick uses the ESP kernel (`instkern.kernel_source`) | only with `BOOT_KERNEL_COPY=1` |
| `osum.mb` | ESP | every boot entry, installer kernel source, OTA | yes |

Sizes (personal profile): see the report `abbild-verschlanken-wurzel-nur-einma`.

ESP size is `content * 1.05 + 4 MiB + ESP_HEADROOM_MIB (24, one staged kernel for OTA)`; `ESP_MIB` is only a minimum.
FAT32 stays: a volume below 65525 clusters would be FAT16 for every spec-conform driver, so the build picks the largest cluster size with at least 66000 clusters. FAT16 would be legal on removable media but is read worse by real firmware; it is not used.

## Dev tools

| Item | Size | In the default personal image | Where it goes |
|---|---|---|---|
| python3 + stdlib zip + extensions | ~25 MB | no | `DEVTOOLS=1` (implied by `HP_STICK=1`) |
| git + `/libexec/git-core` helpers, curl, make, tcc, strace | ~25 MB | no | `DEVTOOLS=1` |
| iwlwifi 8265 ucode | 2.4 MB | yes (private stick only) | unchanged |

`IMAGE_PROFILE=public` defaults to `ROOT_FROM_PART=0`: the live session runs from the RAM root and never writes to the stick.
