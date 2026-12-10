# tools/uihang

Gate `uihang`: a desktop freeze while the kernel keeps running (input arrives, no desktop round completes) must leave a
hang report. `kernel/diag/stall.fi` detects it, `hang.ui_stall` (`kernel/diag/hang.fi`) writes the report and copies it to
the disk slot (`hangslot`), so it survives a power-off. `run.sh` plants the freeze with `stallspin=<ticks>`; the 4 s and clean runs are the counter-proofs.
