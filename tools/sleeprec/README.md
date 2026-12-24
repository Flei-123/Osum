# tools/sleeprec

Purpose: a death inside standby stays readable after the reset (roadmap r434).

Entry point: `bin/heavy bash tools/sleeprec/run.sh` (QEMU, 4 GiB RAM, about 9 boots). `SLEEPREC_OUT=<dir>` keeps
the serial logs. Kernel side: `kernel/pwr/sleepphase.fi`, `sleepreport.fi`; gate id `sleeprec` in `tools/qa`.
