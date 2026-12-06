# compat/linuxkpi/patches

Backports applied to the pinned upstream Linux sources after `fetch.sh` has verified their sha256.

- Layout: `patches/<driver>/NNNN-*.patch` (driver = first column of `sources.tsv`), `-p1` relative to the extracted tree root, applied in name order.
- Caller: `fetch.sh` (and with it `iwlmod.sh`, `iwlfeed.sh`, `gate.sh`, `treeprobe.sh`).
- `iwlwifi/0001-pcie-handle-reset-done-without-msix.patch`: Linux 6.18 handling of `CSR_INT_BIT_RESET_DONE` in the non-MSI-X interrupt path. The shim offers no MSI-X, so 6.12 never saw the firmware reset ACK (`timeout waiting for FW reset ACK (inta_hw=0x0)` + NMI dump on every stop).
- Tests: `compat/linuxkpi/iwlfeed.sh` / `tools/lkpi80211/run.sh` build through `fetch.sh`.
