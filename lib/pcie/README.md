# lib/pcie

PCIe link power planning as pure functions (no config space access, so the kernel and host oracles share the code).

- `l1ss.fi`: L1 PM Substates (L1.1 / L1.2). From the two L1SS capability dwords of a link it computes the control 1 / control 2
  values: common substates, T_POWER_ON, Common_Mode_Restore_Time, LTR_L1.2_THRESHOLD (rules of Linux `aspm.c`, PCIe base spec 5.5.3).

Caller: `kernel/bus/pcil1ss.fi` (opt-out boot word `nopcil1ss`). Gate: `tools/pcil1ss/run.sh` (Python model + mutants).
