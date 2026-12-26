# kernel/ldr

Program and driver-module loading.

- `elf.fi`, `elfstack.fi`, `argpage.fi`, `bigpie.fi`, `shebang.fi`: user program loader.
- `aslr.fi`: user-space ASLR slides (PIE base, stack block, brk, mmap bump region, big arena, lazy region), entropy = kernel DRBG, else RDRAND, else TSC mix. Boot word `noaslr` = fixed layout. Gate: `ONLY=t_aslr bash tools/unterbau/run.sh` (check `aslr.*`, counter-proof `noaslr` in `tools/unterbau/words.txt`). Not randomized: the interpreter (`INTERP_BASE`), non-PIE images, the stack top `ARGS_BASE` (fixed in user libraries); KASLR is not implemented (see docs/research/OS-ARCHITECTURE-PLAN-2026-12.md Phase 0).
- `module.fi`: signed `.omod` loader (placement, relocation, init/exit calls, retire-on-fault flag). A module links against the kernel and the one provider its package names (`requires=`), never against other loaded modules.
- `modtab.fi`, `modidx.fi`, `modpolicy.fi`, `auxslot.fi`, `slotattach.fi`: module slots and policy.
- `modcall.fi`: guarded calls into module code (one guard slot per task).
- `modguard.fi`: ring-0 fault recovery for guarded calls; called from `arch/x86_64/trap.fi`. A fault inside module code unwinds to the call site, the module is marked faulted (never entered or freed again), the driver store bans its package.
- `modcall.fi` also stamps each armed call; `modguard.recover_overdue` (timer tick in `trap.fi`) unwinds a guarded call that has not returned after 30 s without progress (firmware reads restart the clock), so an endless loop in module init/probe cannot hold the driver store gate forever.
- Fault log (klog, source = module name, 8 characters): `fault vec,offset: <vector> <offset>` (0x100 = call deadline), `fault base,cr2: <base> <cr2>`, up to 12 `caller off,sp: <offset> <stack offset>` lines. Resolve offsets with `python3 tools/module/modaddr.py <file.omod> <offset>`; `/proc/modules` lists loaded and retired modules with size and base.
- `bootmod.fi`: multiboot module 0 = root image (RAM block source, CRC check).
- `bootkern.fi`: first extra multiboot module whose name ends in `.mb` = the boot kernel image, read through `/proc/bootkernel` by the installer (`instkern.kernel_source`). Gate: `tools/bootkernel`.
- `modlog.fi`: module `k_puts` output goes to serial and to klog (source `mod`).
- `modsym.fi`: address -> module name + offset for panic traces and fault logs.

Gates: `tools/modfault` (fault recovery), `tools/drvstore`, `tools/drvloose`, `tools/lkpi80211/ax201.sh`.
