# tools/ring3entry

Gate `ring3entry` (`run.sh`, host only): `check.py` reads the assembly and refuses a routine that loads the user stack and
leaves through `sysretq` without `cli` before it. Covers `kernel/arch/x86_64/{switch,isr}.s`.
