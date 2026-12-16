# compat/linuxkpi/patches

Backports applied to the pinned upstream Linux sources after `fetch.sh` has verified their sha256.

- Layout: `patches/<driver>/NNNN-*.patch` (driver = first column of `sources.tsv`), `-p1` relative to the extracted tree root, applied in name order.
- Caller: `fetch.sh` (and with it `iwlmod.sh`, `iwlfeed.sh`, `gate.sh`, `treeprobe.sh`).
- `iwlwifi/0001-pcie-handle-reset-done-without-msix.patch`: Linux 6.18 handling of `CSR_INT_BIT_RESET_DONE` in the non-MSI-X interrupt path. The shim offers no MSI-X, so 6.12 never saw the firmware reset ACK (`timeout waiting for FW reset ACK (inta_hw=0x0)` + NMI dump on every stop).
- `iwlwifi/0004-service-the-polled-interrupt-only-while-enabled.patch`: `_iwl_enable_interrupts`/`_iwl_disable_interrupts` tell the shim (`lkpi_irq_set_active`) when the device may assert its line, so `msleep`/`usleep_range` poll the ISR only while interrupts are enabled; the non-ICT cause read treats all ones as no cause (as the ICT path does). Without it the ISR ran during power-up and reset, read garbage and raised `Hardware error detected` plus `RF_KILL`.
- `iwlwifi/0006-fw-skip-error-dump-collection.patch`: `iwl_fw_dbg_collect_sync` only releases the dump request. The port has no coredump consumer (`dev_coredumpsg` is a stub); the work item stays queued after a firmware error until the restart ticks the clock, and then the dump read the half-stopped device and faulted (`#GP`, NULL driver object) in the `iwl.sh` joinbad VM.
- Tests: `compat/linuxkpi/iwlfeed.sh` / `tools/lkpi80211/run.sh` build through `fetch.sh`.
