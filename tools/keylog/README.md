# tools/keylog

Gate `keylog` (`run.sh`): typed keys reach the serial log only in a gate boot (`keylog` boot word on a test
kernel); shipped kernels do not contain the code (`kernel/drv/hid/keylog.fi`, stub `keylog-off.fi`).
Gates that read `key: ` lines add `keylog` to their kernel command line.
