# kernel/arch/x86_64

x86-64 CPU code: boot entry (`start.s`, `boot.s`), interrupt tables (`idt.fi`, `isr.s`), local APIC and the 2 MiB device
windows (`apic.fi`), SMP bring-up (`smp.fi`, `smp.s`, `smppark.fi`), FPU state, traps, hypervisor support (`hv.fi`, `vmcb.fi`).

Cache attributes (`pat.fi`):
- `program_wc` sets IA32_PAT entry 4 to write-combining. Init stage S_CORE calls it right after the IDT is up (`init/stage_core.fi`);
  the frame buffer calls it again (`gfx/fb/fbdraw.pat_setup`). Other cores copy the value in their timer tick (`sched.pat_here`).
- `huge_bits` turns UC/WC/WB into the PWT/PCD/PAT bits of a 2 MiB entry, used by `apic.map_range_attr` for `k_ioremap_attr`
  (`bus/drvhw.fi`, linuxkpi `ioremap_wc`).

Gates: `boot`, `gcbridge` (`tools/drm/gcbridge.sh` checks the WC window carries the PAT bit and the boot line `pat: index 4 WC`).

Interrupt-class counters (`irqstat.fi`): per-CPU counts of TLB shootdown IPIs and fine (hrtimer) ticks, bumped in `trap.fi`
and shown as the `TLB:` / `FIN:` rows of `/proc/interrupts` (`fs/procfs/pfinterrupts.fi`) next to `LOC:` (`cpu.C_TICKS`, which also
counts the reschedule kicks because they use the timer vector). Use them to tell what ends an idle core's MWAIT.
