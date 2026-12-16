# AMD Renoir-family iGPU: power without a driver

Target: Lenovo ThinkBook 15 G4 ABA (Ryzen 7 5825U "Barcelo", iGPU PCI `1002:15e7`). Under OrientOS the
device draws about 31.5 W at idle (85 C, fans on); Windows needs about 5 W. Package RAPL shows only about
5.4 W, so about 25 W sit outside the CPU domain. Main suspect (UNPROVEN): the iGPU has no driver
(`/proc/gpu` says `gpu0.name fb`, GOP framebuffer only) and stays in whatever state the firmware left it,
like Linux with `nomodeset`.

All source references are Linux 6.12.101 (`compat/linuxkpi/sources.tsv`), paths relative to
`drivers/gpu/drm/amd/`. Nothing here was verified on the device (it was offline while this was written).

## 1. Which Linux code path applies

- PCI `1002:15e7` is `CHIP_RENOIR|AMD_IS_APU` (`amdgpu/amdgpu_drv.c:2078`, next to 1636/1638/164c).
  Because the id is not 1636/164c it gets `AMD_APU_IS_GREEN_SARDINE` (`amdgpu/amdgpu_device.c:1960-1967`).
- Register bases come from `vega10_reg_base_init()` (`amdgpu/soc15.c:693-696`, `amdgpu/vega10_reg_init.c`),
  i.e. the `IP_BASE` tables of `include/vega10_ip_offset.h` (the `#define MP1_BASE__INST0_SEG0 0x16200` of
  that header is not used by the driver: the `IP_BASE MP1_BASE` table at line 61 says `0x16000`, and the
  `mp_12_0_0_offset.h` offsets (0x0282...) are relative to that).
- Power management is the SMU12 "swsmu" stack: `pm/swsmu/smu12/{smu_v12_0.c,renoir_ppt.c}`,
  common mailbox code in `pm/swsmu/smu_cmn.c`, message ids in `pm/swsmu/inc/pmfw_if/smu_v12_0_ppsmc.h`.
- Linux flags for this family (`amdgpu/soc15.c:1130-1157`): clock gating MGCG/CGCG/LS for GFX, SDMA, VCN, JPEG,
  MC, HDP, ATHUB, DF; power gating `SDMA|VCN|JPEG|VCN_DPG`. There is NO `AMD_PG_SUPPORT_GFX_PG` flag, so
  `smu_v12_0_set_gfx_cgpg()` returns early (`pm/swsmu/smu12/smu_v12_0.c:120-127`).

## 2. The SMU mailbox (what the modules talk to)

The driver mailbox lives in the MP1 block of the register BAR (BAR5, 512 KB, `adev->rmmio`):
`renoir_set_ppt_funcs()` (`pm/swsmu/smu12/renoir_ppt.c:1499-1501`) selects

| role | register | dword index | byte offset in BAR5 | source |
|---|---|---|---|---|
| message | MP1_SMN_C2PMSG_66 | 0x16282 | 0x58A08 | `include/asic_reg/mp/mp_12_0_0_offset.h:250` |
| argument / reply | MP1_SMN_C2PMSG_82 | 0x16292 | 0x58A48 | same file :282 |
| response | MP1_SMN_C2PMSG_90 | 0x1629A | 0x58A68 | same file :298 |

(index = MP1 base 0x16000 + register offset; byte offset = index * 4, as `RREG32()` does.)
The display driver uses a SEPARATE mailbox in the same block (`display/dc/clk_mgr/dcn21/rn_clk_mgr_vbios_smu.c:82-131`):
C2PMSG_67 (0x16283) / _83 (0x16293) / _91 (0x1629B) with its own message numbering. The modules only read it.

Protocol (`pm/swsmu/smu_cmn.c:227-233` and `:407-470`): wait until the response register is non-zero (previous
message done), write 0 to the response register, write the argument, write the message id, poll the response
register until it is non-zero, read the reply from the argument register. Responses
(`smu_v12_0_ppsmc.h:28-32`): 0x01 OK, 0xFF failed, 0xFE unknown message, 0xFD rejected (prerequisite),
0xFC busy. Linux polls up to `usec_timeout * 20` microseconds (`smu_cmn.c:109-122`, `amdgpu/amdgpu.h:278`: 100 ms,
so about 2 s); on the first message after driver load it does not wait for the previous response because the
register may still be 0 (`smu_cmn.c:~430-445`, state `SMU_FW_INIT`).

Version decode (`smu_v12_0.c:73-100`): `GetSmuVersion` reply = program<<24 | major<<16 | minor<<8 | debug.
Interface version: `SMU12_DRIVER_IF_VERSION 14` (`pm/swsmu/inc/pmfw_if/smu12_driver_if.h:30`).

## 3. What the Linux driver does, in order (and what a driverless iGPU misses)

1. `smu_hw_init()` (`pm/swsmu/amdgpu_smu.c:1800-1867`), APU branch lines 1824-1834: `PowerUpVcn`, `PowerUpJpeg`
   (via `renoir_dpm_set_vcn_enable`/`_jpeg_enable`, `renoir_ppt.c:648-689`), `SetGfxCGPG` (skipped on this family).
   The comments in the message list say ISP, VCN and SDMA are "power gated by default"
   (`smu_v12_0_ppsmc.h:43-46`), so Linux powers them UP before it uses them.
2. `smu_smc_hw_setup()`: default DPM clock table (`TransferTableSmu2Dram`, `smu_v12_0.c:~198`), watermarks
   for the display (`renoir_set_watermarks_table`, `renoir_ppt.c:1062`), performance level AUTO
   (`renoir_unforce_dpm_levels`, `:718-752`).
3. IP late init: clock gating (GFX MGCG/CGCG need the RLC firmware in "safe mode"), power gating of VCN/JPEG/SDMA
   (`PowerDownVcn` etc.; `vcn_v2_0.c:1808-1815` says the VCN block itself is gated by the SMC), and finally GFXOFF:
   `gfx_v9_0_set_powergating_state()` (`amdgpu/gfx_v9_0.c:5209-5252`) -> `amdgpu_gfx_off_ctrl()`
   (`amdgpu/amdgpu_gfx.c:803-855`) -> `AllowGfxOff` (`smu_v12_0_gfx_off_control`, `smu_v12_0.c:157-179`).
   GFXOFF is a hand-shake between the SMU and the RLC microcode that the driver has loaded.
4. DPM runs inside the SMU firmware; the driver only sets limits (`SetHardMinGfxClk`/`SetSoftMaxGfxClk`,
   `smu_v12_0_set_soft_freq_limited_range`, `smu_v12_0.c:212-262`). `renoir_is_dpm_running()` is hard-wired to true
   (`renoir_ppt.c:1351-1364`): the firmware has all features on without the driver.

What a driverless iGPU therefore lacks: (a) clock gating programmed by the driver, (b) RLC firmware and GFXOFF,
(c) the display watermarks that let the SMU lower FCLK/memory clocks, (d) any DPM limit. Which of these costs the 25 W
is NOT known; only the live measurement (see section 6) can tell.

## 4. Candidate levers, ranked by evidence and risk

"In the safe set" = the probe/power modules may send it; everything else is refused by `smucmd.fi` even if requested.

| lever | SMU message (id) | Linux call site | prerequisite | verdict |
|---|---|---|---|---|
| cap GFXCLK at the lowest DPM clock | `SetHardMinGfxClk` (0x31), `SetSoftMaxGfxClk` (0x30), value MHz from `GetMinGfxclkFrequency` (0x2C) | `renoir_force_dpm_limit_value()` `renoir_ppt.c:691-716`, `renoir_set_performance_level(LOW)` `:958-1060`, `smu_v12_0_set_soft_freq_limited_range` | none (sysfs `power_dpm_force_performance_level=low` does it at any time with the display running) | IN the safe set (`amdpwr-gfxlow`); restore = `amdpwr-gfxauto` (`renoir_unforce_dpm_levels`) |
| power down VCN / JPEG | `PowerDownVcn` (0xB), `PowerDownJpeg` (0x3B) | `renoir_dpm_set_vcn_enable(false)` / `_jpeg_enable(false)` `renoir_ppt.c:648-689` | Linux sends them after `PowerUp*`; the header says the blocks are gated by default, so a no-op or "0xFD rejected" is the expected reply | IN the safe set (`amdpwr-vcnjpeg`), undo = `amdpwr-vcnup`. Not expected to save power |
| allow GFXOFF | `EnableGfxOff` = `AllowGfxOff` (0x7); undo `DisableGfxOff` (0x8) | `smu_v12_0_gfx_off_control()` `smu_v12_0.c:157-179` | RLC firmware running and PG registers programmed; a driverless iGPU has neither | EXPERIMENTAL (`amdpwr-gfxoff`/`amdpwr-gfxon`), expected to do nothing. Undo waits for SMUIO status 2 like Linux (500 ms) |
| `PowerDownSdma`, `PowerDownIspByTile` | 0xD, 0x9 | `smu_v12_0_powergate_sdma` `:109-118` | header: gated by default | NOT sent (no benefit expected) |
| cap FCLK/SOCCLK, `SetAllowFclkSwitch`, watermarks | 0x32/0x33/0x3F/0x13/TransferTableDram2Smu | `renoir_force_dpm_limit_value` (MCLK, SOCCLK), `renoir_set_watermarks_table` | Display Core must provide the watermark table; a too low FCLK makes the display underflow (no recovery without a driver) | NOT sent: needs the display driver |
| `SetGfxCGPG`, `PowerUpGfx`, `ForcePowerDownGfx`, `GfxDeviceDriverReset`, `SoftReset`, `GpuChangeState` | 0x2F, 0x6, 0x25, 0x1E, 0x2E, 0x37 | various | reset/power-sequencing semantics | NEVER (D3 or a GFX power-down would blank the GOP picture) |
| PCI D3hot of the iGPU | - | - | the DCN scans out the GOP framebuffer | NEVER (loses the picture). The sibling functions (audio 1002:1637, ACP 1022:15e2, PSP 1022:15df) could go to D3hot but save little; only their PM state is read (`amdpci`) |

Smallest sensible path: (1) read everything (`amdpci`, `amdprobe`), (2) if GFXCLK idles at its maximum, cap it with
`amdpwr-gfxlow` and compare `/proc/battery rate`, (3) only if that shows an effect, consider the rest.
If GFXCLK already idles at the minimum, the 25 W are not in the GFX DPM and the cheap SMU levers are exhausted: the
next step is a real driver (roadmap r1443/r1419, amdgpu on the linuxkpi base) or finding the consumer elsewhere
(panel at 100 %, NVMe without APST, EC fan curve).

## 5. Registers the probe reads (all always-on blocks, no GC/VCN/DCN access)

| value | dword index | byte offset | source |
|---|---|---|---|
| GFXOFF status, bits 2:1 (0 GFXOFF, 1 leaving, 2 not in GFXOFF, 3 entering) | SMUIO 0x16800 + 0x00C8 = 0x168C8 | 0x5A320 | `asic_reg/smuio/smuio_12_0_0_offset.h:24`, `..._sh_mask.h:25-26`, `smu_v12_0.c:144-155`, base `vega10_ip_offset.h` SMUIO |
| same status, older name | PWR 0x16A00 + 0x0183 = 0x16B83 | 0x5AE0C | `asic_reg/pwr/pwr_10_0_offset.h:24`, `pm/powerplay/hwmgr/smu10_hwmgr.c:340-343` |
| die temperature | THM 0x16600 + 0x0000 = 0x16600 | 0x59800 | `asic_reg/thm/thm_10_0_offset.h:28`, `smu10_hwmgr.c:1284-1296` (bits 31:21 in 1/8 K steps, range-select bit 19 = minus 49 C) |
| mailbox state (msg/arg/response) and DC mailbox | 0x16282 / 0x16292 / 0x1629A, 0x16283 / 0x16293 / 0x1629B | see section 2 | section 2 |
| PCI PM control/status, PCIe link, BARs | config space | - | PCI spec; the kernel's `k_pcicfg_read`/`k_pcibar` |

NOT read on purpose: GC registers (RLC_GPM_STAT, GRBM...), VCN/UVD registers, DCN registers. A power-gated block can
stall or hang the register bus and nothing in the sources proves otherwise for a driverless iGPU. So the VCN state is
reported as `n/a`; the reply of `PowerDownVcn` (OK vs 0xFD) is the only indication.

## 6. Metrics table (GetMetricsTable) is deliberately not requested

The real clocks and power rails (`SmuMetrics_t`: `ClockFrequency[]`, `Power[VDDCR_VDD,VDDCR_SOC]`, `CurrentSocketPower`,
`ApuPower`, `smu12_driver_if.h`) come from `TransferTableSmu2Dram` (`smu_cmn_update_table`, `smu_cmn.c:944`): the SMU
DMA-writes 4 KB to an address set by `SetDriverDramAddrHigh/Low`. Linux passes the MC address of a VRAM buffer object;
whether a physical RAM frame would be interpreted correctly without the GPU memory controller set up is not documented,
and a wrong destination corrupts memory. So the probe uses the register-only queries instead: `GetGfxclkFrequency` (0x2A),
`GetFclkFrequency` (0x2B), `GetMinGfxclkFrequency` (0x2C), `GetMaxGfxclkFrequency` (0x2D); replies in MHz
(`renoir_get_dpm_ultimate_freq`, `renoir_ppt.c:280-381`).
Follow-up if the SMU power split is needed: (a) the Ubuntu live comparison (`gpu_metrics`, `amdgpu_pm_info`), or (b) a
metrics read into the UMA carve-out through BAR0 after `MC_VM_FB_LOCATION_BASE` has been read (needs a hardware test).

## 7. Live test (what the modules are for)

Procedure and commands: `tools/amdprobe/README.md`. Measure `/proc/battery rate` (mW, battery, adapter unplugged, at least
3 minutes) and package RAPL (`tools/pwrprobe`) before and after each step. The decision table:

| reading | meaning | next |
|---|---|---|
| GFXCLK near max, GFXOFF status 2 | GFX DPM pinned | `amdpwr-gfxlow`, compare rate |
| GFXCLK already at the minimum | GFX DPM fine | look elsewhere (panel, NVMe, EC), or real driver |
| mailbox layout check fails | offsets differ on Barcelo (IP discovery) | read the discovery table before any write |
| rate unchanged after every step | the iGPU is not the cause (or needs the full driver) | Ubuntu live `nomodeset` vs default |
