# tools/modfault

Gate `run.sh`: a driver module that dereferences a wild pointer in `module_init` must not stop the kernel. The fault is recovered in `kernel/ldr/modguard.fi`, the module is retired and its package banned for the boot.

- Module under test: `module/store/faultdemo.fi`
- Kernel side: `kernel/ldr/{modcall,modguard,modsym}.fi`, hook in `kernel/arch/x86_64/trap.fi`
- Counter-proof: run with `MODFAULT_KERNEL=<kernel without modguard>`; the kernel stops with EXCEPTION.
