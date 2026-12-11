# docs/gpu

GPU design notes that belong to one topic. `MESA-INTEL.md`: decision and stages for Mesa
iris (HP, Gen9) and crocus (Dell, Gen7.5) on an own i915-compatible uAPI (decision superseded by GPU-PLAN v3 section 6.1). Overall GPU plan: `docs/GPU-PLAN.md`.

`AMD-RENOIR-POWER.md`: power management of the Renoir-family iGPU (Ryzen 5000U, PCI 1002:15e7) without an amdgpu
driver: what the Linux driver does, which SMU messages are safe, how the live probe and power modules
(`module/store/amdprobe.fi`, `amdpci.fi`, `amdpwr/`, `tools/amdprobe/`, gate `amdprobe`) use them.
