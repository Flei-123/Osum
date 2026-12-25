# tools/modfault

Gate `run.sh`: a driver module that dereferences a wild pointer, faults on a stack of its own or never returns from `module_init` must not stop the kernel. The fault is recovered in `kernel/ldr/modguard.fi`, the module is retired and its package banned for the boot.

- Modules under test: `module/store/faultdemo.fi` (wild pointer), `module/store/stackdemo.fi` (`ud2` on a stack in the module image, as linuxkpi's deferred work does) and `module/store/spindemo.fi` (endless loop in `module_init`, cut off after the 30 s call deadline in `modcall.overdue`, recovered from the timer tick in `trap.fi`)
- Kernel side: `kernel/ldr/{modcall,modguard,modsym}.fi`, hook in `kernel/arch/x86_64/trap.fi`
- Counter-proof: run with `MODFAULT_KERNEL=<kernel without modguard>`; the kernel stops with EXCEPTION.
