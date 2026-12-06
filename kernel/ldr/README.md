# kernel/ldr

Program and driver-module loading.

- `elf.fi`, `elfstack.fi`, `argpage.fi`, `bigpie.fi`, `shebang.fi`: user program loader.
- `module.fi`: signed `.omod` loader (placement, relocation, init/exit calls, retire-on-fault flag).
- `modtab.fi`, `modidx.fi`, `modpolicy.fi`, `auxslot.fi`, `slotattach.fi`: module slots and policy.
- `modcall.fi`: guarded calls into module code (one guard slot per task).
- `modguard.fi`: ring-0 fault recovery for guarded calls; called from `arch/x86_64/trap.fi`. A fault inside module code unwinds to the call site, the module is marked faulted (never entered or freed again), the driver store bans its package.
- `modcall.fi` also stamps each armed call; `modguard.recover_overdue` (timer tick in `trap.fi`) unwinds a guarded call that has not returned after 30 s without progress (firmware reads restart the clock), so an endless loop in module init/probe cannot hold the driver store gate forever.
- `modsym.fi`: address -> module name + offset for panic traces and fault logs.

Gates: `tools/modfault` (fault recovery), `tools/drvstore`, `tools/drvloose`, `tools/lkpi80211/ax201.sh`.
