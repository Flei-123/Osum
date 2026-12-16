# INTEL-GPU — Intel display bring-up on the HP (07.11.2026, W-INTEL-GPU phase 1)

Status: **identification + read-only evidence done on the real HP. No driver code yet** (phase 1b). All values below were read from the HP with the existing tools `/bin/lspci -v`, `/bin/pcicfg`, `/bin/regdump` (SYS_OSUM_DBG, read ops only, no `--write`). Offsets are from memory of the public i915/PRM register layout and were **checked against these real values** (decode plausible = offset confirmed).

## 1. Identification (HP-ORIENTOS, subsystem 103c:827d)

| Item | Value | Meaning |
|---|---|---|
| GPU | `00:02.0 8086:5916` rev `0x02`, class 0x030000 | Intel HD Graphics 620, Kaby Lake GT2 (U), **Gen9.5, display ver 9** |
| Host bridge | `00:00.0 8086:5904` | KBL-U host bridge (BDSM mirror at 0xb0 = 0xb4800001) |
| PCH | LPC `00:1f.0 8086:9d4e` | Sunrise Point-LP family (SPT-LP): PCH panel power + PCH backlight regs apply |
| Thunderbolt | `8086:15da` x4, xHCI `8086:15db` | Alpine Ridge: external DP/HDMI go through DDI B/C (not measured) |
| BAR0 | `0x1ff2000000`, 16 MiB, 64-bit | registers 0..8 MiB, GGTT 8..16 MiB |
| BAR2 | `0x1fc0000000`, 256 MiB, prefetch | aperture |
| BAR4 | I/O `0x3000`, 0x40 | legacy VGA index/data |
| cfg 0x50 (GMCH_CTRL) | `0x01c1` | GMS=1 → 32 MiB stolen, GGMS=3 → 8 MiB GTT |
| cfg 0x5c (BSM) | `0xb4800001` | stolen memory base `0xb4800000` (locked) |
| cfg 0xfc (ASLS) | `0xb1f68018` | OpRegion (VBT: panel timings, DDC pins, backlight type) — not read yet |
| caps | vendor 0x40, PCIe 0x70, MSI 0xac, PM 0xd0 | cmd = 0x0007 (MEM+IO+BM on, GOP running) |

`/proc/drivers` shows `unclaimed pci 00:02.0 8086:5916 class=0300`; the existing rows `vmsvga` / `virtio-gpu` use `drvclass.CLS_DISPLAY` (no `gpu` class exists; reuse CLS_DISPLAY).

## 2. Real register values (firmware/GOP state, read-only)

| Register | Offset | Value | Decode |
|---|---|---|---|
| PIPESRC_A | 0x6001c | 0x077f0437 | 1920x1080 |
| TRANS_HTOTAL/HBLANK_EDP | 0x6f000/04 | 0x0837077f | active 1920, total 2104 |
| TRANS_HSYNC_EDP | 0x6f008 | 0x079f078f | sync 1936..1952 (16), back porch 152 |
| TRANS_VTOTAL/VBLANK_EDP | 0x6f00c/10 | 0x045b0437 | active 1080, total 1116 |
| TRANS_VSYNC_EDP | 0x6f014 | 0x0448043a | sync 1083..1097 (14), back porch 19 |
| TRANSCONF_EDP | 0x7f008 | 0xc0000000 | enabled + state, progressive. PIPECONF_A/B (0x70008/0x71008) = 0: **eDP transcoder carries pipe A** |
| TRANS_DDI_FUNC_CTL_EDP | 0x6f400 | 0x82200002 | enable, DP SST, 6 bpc, input pipe A, 2 lanes, hsync/vsync negative. Transcoder A (0x60400) = 0x30000, off |
| PIPE_DATA_M1/N1_EDP | 0x6f030/34 | 0x7e4b3333 / 0x00800000 | TU 64, M/N = 0.5875 |
| PIPE_LINK_M1/N1_EDP | 0x6f040/44 | 0x00042d82 / 0x00080000 | 0.5222 = pclk/270 MHz |
| **Native mode** | derived | | **1920x1080, pixel clock 141.000 MHz (0.5875 x 240), 2104x1116 total = 60.05 Hz, 6 bpc, eDP 2 lanes HBR 2.7 Gb/s** |
| DDI_BUF_CTL_A | 0x64000 | 0x80000003 | enable, 2 lanes, init-display-detected |
| DP_TP_CTL_A / STATUS | 0x64040/44 | 0x80040300 / 0 | enable, SST, enhanced framing, link trained (normal) |
| DP_AUX_CH_CTL_A | 0x64010 | 0x0410023f | idle, last msg 1 byte, 600 us timeout |
| DPLL_CTRL1/2/STATUS | 0x6c058/5c/60 | 3 / 0x00a00001 / 0x11 | DPLL0 override, link-rate field 1 (2.7 Gb/s), DDI A on DPLL0 |
| LCPLL1_CTL | 0x46010 | 0xc0000000 | enabled + locked |
| CDCLK_CTL | 0x46000 | 0x0c000544 | **675 MHz** (sel 3, decimal 0x544) |
| DSSM / DFSM | 0x51004 / 0x51000 | 1 / 0x20400042 | ref clock field 0 (24 MHz), cdclk limit 675 |
| FUSE_STATUS | 0x42000 | 0x8e000000 | download done, PG0/1/2 distributed |
| PLANE_CTL_1_A | 0x70180 | 0x84000000 | enabled, XRGB8888, linear |
| PLANE_STRIDE/SIZE/SURF_1_A | 0x70188/90/9c | 0x78 / 0x0437077f / 0 | 120 x 64 = 7680 B/line, 1920x1080, **framebuffer at GGTT offset 0** |
| PP_STATUS/CONTROL | 0xc7200/04 | 0x80000008 / 0x7 | panel on, sequencer idle; power on + reset + backlight enable |
| PP_ON/OFF_DELAYS/DIVISOR | 0xc7208/0c/10 | 0 / 0x01f40000 / 0x0004af06 | off delay 0x1f4 (50 ms) |
| BLC_PWM_PCH_CTL1/CTL2 | 0xc8250/54 | 0x80000000 / 0x1d4c1d4c | PCH PWM enabled, period 7500, duty 7500 (100 %) |
| BLC_PWM_CPU_CTL2/CTL | 0x48250/54 | 0x80000000 / 0 | CPU PWM enable bit set, duty 0 |
| PWR_WELL_CTL1..4 | 0x45400.. | 0xf000000f 0x50000005 0x40000000 0x50000005 | wells on |
| DC_STATE_EN | 0x45504 | 0 | no DC states (no DMC firmware) |
| GMBUS2 | 0xc5108 | 0x800 | HW_RDY, idle |

Generation check: DDI A + eDP transcoder, DPLL0/CDCLK on LCPLL1, PCH PPS/backlight, universal plane regs 0x70180 — all Gen9 (SKL/KBL) layout. **Not** BXT/GLK (PPS at 0xc7200 + backlight at 0xc8250 are the SPT-PCH variant).

## 3. Consequences

- The internal panel is **eDP**: EDID/DPCD must come over **DP AUX channel A** (0x64010 ctl, 0x64014.. data, I2C-over-AUX address 0x50). GMBUS (0xc5100.., pins 5/4/6 for DDI B/C/D) serves only HDMI/DVI/VGA ports. Both need register **writes** (AUX/GMBUS only, not scanout) — kept out of the read-only phase.
- The firmware mode is already known without EDID: read it back from the eDP transcoder (table above). A same-mode modeset needs only that readback + DPLL0/CDCLK/PPS/backlight values, no EDID.
- DMC firmware is absent (DC_STATE_EN=0): do not enable DC states; modeset must keep CDCLK 675 MHz and DPLL0 as the firmware left them.

## 4. Build plan (phase 1b, not started)

1. `lib/gpu/intel/` (host-testable, `--profile=kernel` clean, register access through `fn(u64) -> u64` / `fn(u64, u64)` accessors like `lib/ntfsshrink/shrink.fi`): `ids.fi` (5916 → gen9.5 table), `regs.fi` (offsets above), `timing.fi` (decode HTOTAL..VSYNC, M/N → pclk), `dump.fi` (text report), `aux.fi` (AUX transaction + I2C-over-AUX EDID), `gmbus.fi`, `edid.fi` (block + checksum + preferred DTD), `hpd.fi` (SDEISR 0xc4000 / DE_PORT_ISR 0x44440 decode).
2. `kernel/drv/gpu/intel/{probe,mmio,proc}.fi`: map BAR0 with `apic.map_range` (as `pcidbg.mmio_window`), row `intel-gpu pci 8086:*/0300` in `kernel/bus/drvreg.fi` with `CLS_DISPLAY`, boot word `intelgpu` (M_* in kstate + bootwords_store.fi, default OFF), `/proc/intelgpu` text. Word `intelgpuedid` adds AUX/GMBUS transactions. Word `intelgpumode` (phase 2) adds modeset.
3. Host model `tools/intelgpu/run.sh` + `oracle.fi`: register-file model with GMBUS/AUX state machines, **the real HP values from section 2 as decode fixtures**, mutation counter-proofs like `tools/usbnet/run.sh`; summary line `INTELGPU: N passed, M failed`, rows in `tools/qa/gates.tsv` and `summary-required.txt`.
4. Gates before landing: drvstore, classes, k15, smp, bootwords, english.
5. Phase 2 modeset: only same native mode (section 2), sequence PPS off/on, pipe/plane/transcoder/DDI, backlight; watchdog: confirm key within N s else revert to GOP (reboot-to-GOP). Needs HP image with the word and Boss at the machine.

## 5. Phase 1b research notes (07.11.2026, still no driver code)

Sources: Linux 6.12.101 (`include/drm/intel/i915_pciids.h`, `display/intel_dp_aux.c`, `intel_dp_aux_regs.h`, `intel_gmbus_regs.h`) under /root/lkpi-src/tree612.

- **PCI ids Gen9 (exact, from i915_pciids.h).** SKL (gen 9, 25): 1902 1906 190A 190B 190E 1912 1913 1915 1916 1917 191A 191B 191D 191E 1921 1923 1926 1927 192A 192B 192D 1932 193A 193B 193D. KBL (gen 9.5, 22): 5902 5906 5908 590A 590B 590E 5912 5913 5915 5916 5917 591A 591B 591C 591D 591E 5921 5923 5926 5927 593B 87C0. Compact encoding: one u64 bit mask per high byte (0x19, 0x59, bit = low byte, max 0x3D) plus explicit 87C0.
- **AUX channel A send word** (matches the HP idle value 0x0410023f in its low 10 bits): `BUSY<<31 | DONE<<30 | INT<<29 | TIMEOUT_ERR<<28 | TIMEOUT_MAX(3)<<26 | RECV_ERR<<25 | size<<20 | ((18-1)<<5 = 0x220) | (32-1 = 0x1f)`. Data regs 0x64014 + 4*i (5 regs), bytes packed big endian (first byte in the MSB). Header 4 bytes: `req<<4 | addr[19:16]`, `addr[15:8]`, `addr[7:0]`, `len-1`. Requests: I2C write 0, I2C read 1, MOT 4, native write 8, native read 9; payload max 16.
- **AUX flow**: wait !BUSY (3 x 1 ms) -> up to 5 sends: load data, write ctl, wait !BUSY (10 ms), write `status|DONE|TIMEOUT|RECV_ERR` (write-1-to-clear); TIMEOUT -> retry; RECV_ERR -> 400 us pause + retry; DONE -> ok. Reply size = status[24:20], must be 1..20. Reply byte 0 >> 4: native ACK 0 / NACK 1 / DEFER 2; I2C ACK 0 / NACK 4 / DEFER 8.
- **EDID over AUX** (addr 0x50): I2C write offset byte with MOT, then 16-byte I2C reads with MOT, the last one without MOT. DPCD: native read at 0x000 (rev, max rate 0x0A = HBR, lanes & 0x1f) and 0x100/0x101 (current rate, lanes).
- **GMBUS** (external ports only): GMBUS0 0xc5100 pin|100 kHz; GMBUS1 0xc5104 `SW_RDY<<30 | CYCLE_WAIT<<25 | CYCLE_INDEX(2)<<25 | STOP(4)<<25 | count<<16 | index<<8 | addr<<1 | READ`; GMBUS2 0xc5108 HW_RDY bit 11, SATOER (NAK) bit 10, ACTIVE bit 9; GMBUS3 0xc510c data (LE, 4 bytes per read); GMBUS5 0xc5120; pins DPC 4, DPB 5, DPD 6. End: STOP, wait !ACTIVE, GMBUS0 = 0; on NAK reset via GMBUS1.
- **Pixel clock**: `pclk_kHz = round(link_M * link_symbol_kHz / link_N)` with link_symbol 270000 for HBR (DPLL_CTRL1 rate field 1); HP: 273794 * 270000 / 524288 = 141000. Refresh = pclk / (htotal * vtotal).
- **Kernel hook points**: `kernel/bus/drvreg.fi` rows (MAXR 40, 28 used): add `D_INTEL_GPU = 28`, `reg(name, 1, 0x8086, 0, 0x300, 0x1FF, 0)` + `set_class(CLS_DISPLAY)`. Boot words: `kstate.fi` mode bits 1292..1343 are free (MODE_WORDS 21), add `M_*` + export, `kernel/init/bootwords_store.fi` with `cmdword.find` (whole word: `intelgpu` and `intelgpuedid` are independent, tools/bootwords checks this, so bind when either is set). `/proc/intelgpu`: `kernel/fs/procfs/pfnode.fi`, four places per node (G_ id, render dispatch, name to id, listing) exactly like `vmxcaps`. BAR0: `apic.map_range(state, phys, size)`. Delay: per-driver `udelay(state, us)` (ahci.fi, hda.fi), no shared helper yet.
- **Oracle plan** (`tools/intelgpu`): register file with write-1-to-clear AUX status, sink model (DPCD + EDID fixture synthesized from the HP mode: 1920x1080, pclk 14100 x 10 kHz, h 16/16/152, v 3/14/19), assertions: decode equals section 2, snapshot performs 0 register writes, 400 us pause on receive error, EDID checksum rejects a flipped byte; mutation controls on pack order, `+1` field decode, M/N formula, id masks, checksum, timeout handling.

## 6. Phase 1c: measured on the real HP (07.11.2026, HP-ORIENTOS, build ee4223ec)

- MMIO works: the earlier all-zero `regdump 00:02.0 0 0 40` is only the reserved start of BAR0. `0x45400` PWR_WELL_CTL1 = `0xf000000f`, `0x45404` = `0x50000005`, so the AUX power well is on. BAR0 is 16 MB: 0..8 MB registers, 8..16 MB GGTT PTEs.
- No kernel with the `intelgpu` word is on the HP (old build, no `/proc/intelgpu`). Evidence was taken with `/bin/regdump --write` (one write per call, no `;` chains, scripts via `/bin/sh /tmp/x.sh` with literal command lines, `$VAR` words are not split).
- **DPCD over AUX** (`0x64014 <- 0x9000000f`, ctl `0xfe40023f`, reply ctl `0x6d10023f` = 17 bytes): `11 0a 82 41 00 00 01 c0 02 00 00 00 0f 0b 00 00` = DPCD 1.1, max rate 0x0a (HBR 2.7 G), 2 lanes + enhanced framing.
- **EDID over I2C-over-AUX** (offset write with MOT `0x40005000`, 16-byte reads `0x5000500f`, eight reads, final stop read): 128 bytes, header + checksum OK, manufacturer AUO, product 0x422d, base size 290x170 mm, DTD 293x165 mm, DTD = 1920x1080, 141000 kHz, 2104x1116, sync 16/16 and 3/14. Identical to the firmware register readback. Bytes are the fixture in `tools/intelgpu/oracle.fi` (`HP_EDID_HEX`).
- The AUX send word `0xfe40023f` pattern (low bits 0x23f) from section 5 works unchanged on silicon: first try, no retry, no defer.
- **Plane flip** (write `PLANE_SURF_1_A` 0x7019c): `0 -> 0x1000` latched in `PLANE_SURFLIVE_1_A` 0x701ac (`0x20 -> 0x1020`) within one frame; written back to `0`, live back to `0x20`. GGTT PTE 0 = `0xb4800001`, PTEs contiguous from phys `0xb4800000` (the 8.3 MB UEFI framebuffer). Scanout address control via GGTT works; a second buffer needs its own PTEs.
- Library: `lib/gpu/intel/flip.fi` (`flip`, `flip_checked` with rollback to a fallback surface, 4 KiB alignment, SURFLIVE poll with budget). Gate `intelgpu` models the latch and has counter-proofs.
- Next: kernel word that calls `flip_checked` for double buffering (needs GGTT PTE writer for a second buffer), then same-mode modeset with a confirm watchdog (Phase 2).

## 7. Phase 2: GGTT writer, double buffer, same-mode apply with watchdog (07.11.2026)

- `lib/gpu/intel/ggtt.fi`: PTE = phys | 1 (HP value `0xb4800001`), PTE of GGTT offset `o` at BAR0 `0x800000 + (o >> 12) * 8`, `map_linear` writes then reads every PTE back (`G_VERIFY` on a dropped write), refuses unaligned, over 4096 pages, past 4 GiB or past 39 bits without a write.
- `lib/gpu/intel/dbuf.fi`: `setup` refuses unless the claimed front (kernel framebuffer phys) really is what the plane scans out (PTE readback, `D_NOT_FRONT`, no write), then maps the back buffer; `present` = `flip_checked` to the hidden surface with the shown one as fallback, swaps roles only on success; `restore_front`.
- `lib/gpu/intel/confirm.fi`: confirm watchdog (idle/armed/confirmed/reverted), `tick` calls the revert callback exactly once after the deadline.
- `lib/gpu/intel/modeset.fi`: same-mode apply. Only the four eDP transcoder timing registers (HTOTAL, HSYNC, VTOTAL, VSYNC) are re-encoded from the mode and written, after the readback has proven that the encoding equals the running values (`M_MISMATCH` otherwise, zero writes); verify, restore on mismatch. No pipe/DDI/PPS off-on sequence yet.
- Kernel: boot words `intelgpuflip` (back buffer = `frame_run`, copy of the front + marker bar, one checked flip to it, hold 400 ms, flip back) and `intelgpumode` (apply_same + 5 s watchdog + stability check, revert + front restore on failure). Write policy in `kernel/drv/gpu/intel/mmio.fi`: only AUX, PLANE_SURF (flip word), the four timing registers (mode word) and the PTE range of the back buffer; everything else counts in `denied=`. `/proc/intelgpu` shows `flip_*`, `mode_*`, `ptes=`.
- Not wired: the desktop does not draw into the back buffer yet (`fb.flip_setup` is Bochs-VBE only); `igflip.present`/`back_addr` are the hooks.
- HP evidence (07.11., regdump): firmware already maps GGTT beyond the framebuffer (PTE idx 4096 at `0x808000` = `0xb5800001`, contiguous from `0xb4800000`); a PTE write at that offset (`0xb4801001`) read back correctly and was restored to `0xb5800001`. Boot words cannot be set over OTA on the HP, so the kernel path is not run at the HP yet.

## 8. Desktop back buffer (07.11.2026)

- Boot word `intelgpuback` (default off, needs `intelgpu` hardware path: GGTT + front verified by `dbuf.setup`). `igflip.stage` also runs for this word (no marker bar, no self-test unless `intelgpuflip` is set).
- `fb` got a generic hook (`fbdraw.ext_attach(state, hook)`, cell `S_EXT` 0xFF0): `draw_base`, `shown_base` (used by `front_paar`/`front_pixel`) and `flip` call `hook(state, EXT_DRAW|EXT_SHOWN|EXT_PRESENT)`. VBE flipping is unchanged; `kgstage` tries the hook only when `fb.flip_setup` failed.
- `kernel/drv/gpu/intel/igback.fi`: hook = back/front addresses from `gpu.intel.backbuf` state; present = `arch.cache_writeback` + `dbuf.present` (`flip_checked`, rollback to the shown surface).
- `lib/gpu/intel/backbuf.fi`: `commit` returns PRESENTED / RETRY (rolled back, shown unchanged, max 2 retries) / OFF_COPY (3rd miss: restore front, copy the drawn back buffer into the front, `fb.ext_detach`) / OFF / STUCK (restore failed: draw into the shown surface). The WM does a full-frame flush before each flip, so the stale hidden buffer is never reused partially.
- `/proc/intelgpu`: `back_mode=`, `back_presented=`, `back_last=`, `back_offs=`.
- First HP run (9.12., build 8021): setup was fine (`flip_status=7`, `back_mode=1`) but `back_presented=0`, `flip_count=0`. Cause: `fb.flip` is only called from the WM's vsync present path (`wmcompose`/`wmframe`); without the `vsync` word the WM flushed partial rects into the hidden page and never flipped. Fix: `kgstage.surface` turns the vsync path on (and queues a full-screen present) as soon as `igback.attach` succeeds; `nopresent` skips the attach. Guard: `tools/intelgpu/kernel_order.py` rule `kgstage.surface turns the vsync present path on after igback.attach` (+ counter-proof). Needs a second HP run.
- Open: direct writers to `fb.addr` (panic screen, `write_bytes`) bypass the back buffer; not run on the HP.

### 8.1 Present flush without `wbinvd` (07.11.2026)

- `present` no longer runs `wbinvd`. The WM copies the whole frame into the drawn buffer before every flip (`flush_rect 0,0,W,H` + `fb.flip`), so the dirty range is the full buffer; the policy is chosen per drawn buffer by `lib/gpu/intel/flushpol.fi` (`choose`): WC target -> `P_WC` (only `sfence`), else `clflushopt` ranged, else `clflush` ranged, else `wbinvd` (CPU without clflush or with an invalid CPUID line size; valid = power of two 16..256).
- Back buffer as WC: `kernel/drv/gpu/intel/igalias.fi` takes a 2 MiB aligned frame run (`mmframe.frame_run_at`, first 1 GiB), writes the old WB lines back once (`igflush.settle`), then maps the run through the framebuffer window slots with PAT WC (`fb.map_wc` -> `fbdraw.map_run`, only when PAT WC is active and the front is not uncached; needs free window tiles, else falls back). `igflip.back_addr` returns the alias; the physical address goes into the GGTT PTEs unchanged. Reads from a WC alias are slow, but the WM only writes the buffer (copy from its RAM shadow); the give-up path (`leave` copy back -> front) reads once.
- Front drawn (after fallback or with `fbwb`): flushed by the same policy unless the front window is WC/UC.
- CPU detection (`igflush.setup`): CPUID.1 EDX bit 19 (CLFSH), CPUID.1 EBX[15:8]*8 = line size, CPUID.7.0 EBX bit 23 (CLFLUSHOPT). `flush_range` = `mfence`, one `clflush(opt)` per line from the line-aligned start to the line containing the last byte, `mfence`.
- Cost counters (TSC via `time.since`, never a raw subtraction): `/proc/intelgpu` `back_flush=` (0 WC, 1 clflushopt, 2 clflush, 3 wbinvd), `back_wc=`, `back_line=`, `back_syncs=`, `back_sync_cyc_last/max/avg=`, `back_sync_lines=`.
- Gate: `tools/intelgpu/flush.fi` host oracle (policy table, CPUID line size, line counts, dirty-line model with 32/64/128 byte lines, fences, stats) plus 24 mutants in `tools/intelgpu/run.sh`.
- Not measured on silicon: HP offline. Known limits: a stale WB copy of the back buffer in another core's cache via the identity map could in theory be evicted over the WC data (settled once at setup, never touched afterwards); WC buffers are drained by `sfence` on the presenting core (`flip_ext` and `sync` both issue it).

## 9. Phase 3a: blitter engine submission library with hang watchdog (08.11.2026)

- Why the blitter (BCS, base `0x22000`): Gen9 has no legacy ring mode (execlists are mandatory since Skylake), and the BCS logical context is two pages (ppHWSP + register state) instead of the ~22-page render image. A GGTT-only `MI_STORE_DWORD_IMM` needs no PPGTT, no batch buffer and no 3D state.
- `lib/gpu/intel/engregs.fi`: engine offsets (`TAIL 0x30, HEAD 0x34, START 0x38, CTL 0x3c, HWS_PGA 0x80, MI_MODE 0x9c, RESET_CTL 0xd0, ELSP 0x230, MODE 0x29c, CSB 0x370, CSB_PTR 0x3a0`), `GDRST 0x941c` (BLT bit 3), Gen9 GT forcewake `0xa188` / ack `0x130044`, masked-register helpers. All from Linux 6.12 `intel_engine_regs.h`, `intel_gt_regs.h`, `intel_uncore.c` (BCS range is in the GT forcewake domain).
- `fwake.fi`: forcewake get/put with a bounded ack poll (50 x 20 us); no ack -> the request is withdrawn, nothing else is written.
- `micmd.fi`: MI encoders (`MI_STORE_DWORD_IMM_GEN4 | MI_USE_GGTT` = `0x10400002`, `MI_USER_INTERRUPT`, `MI_BATCH_BUFFER_END`, `MI_LOAD_REGISTER_IMM` posted). `ring.fi`: ring writer (4 KiB..2 MiB, 8-byte gap, qword-aligned tail, `RING_CTL = (size - 4096) | VALID`).
- `lrc.fi`: Gen9 xcs context image after `gen9_xcs_offsets` (blocks 1-3, 69 dwords, absolute register offsets, `CONTEXT_CONTROL = 0x000f0009`: restore inhibit + no syn switch), ring start/ctl/head/tail slots, descriptor `lrca | VALID | legacy-32b << 3 | PRIVILEGE | id << 32`.
- `elsp.fi`: ELSP write order for Gen8-10 without the control register (element 1 = 0, 0, then upper, lower of element 0), CSB drain (6 entries, pointer 7 = after reset), read pointer ack.
- `ereset.fi`: engine reset = `RESET_CTL` request, wait ready (bounded), `GDRST` domain bit, wait clear (bounded), withdraw request. Not ready -> forced reset; GDRST stuck -> `R_STUCK`.
- `engine.fi` + `submit.fi`: `setup` (alignment, forcewake, image, HWS_PGA, run list on, STOP_RING off, readback of MODE) and `run_dwords`/`run_store`: every submission ends with a fence (store seqno to the HWS page + user interrupt). Wait is bounded (100 x 100 us). Timeout = hang: engine reset, context head moved to the tail (bad commands are skipped, never replayed), execlists re-enabled; GDRST stuck -> engine `DEAD`, every later call returns `S_DEAD` with zero register writes. Forcewake is released on every path. Worst case per call ~13 ms.
- Gate `tools/intelgpu/engine.fi`: software model of the BCS (masked registers, forcewake ack, ELSP latch, context restore from the image, MI parser executing NOOP/STORE/USER_INTERRUPT from the ring, unknown opcode = hang, CSB events, GDRST/RESET_CTL) with injections (no ack, mode refused, reset not ready, GDRST stuck, dropped store). 109 promises, 27 mutants in `tools/intelgpu/run.sh`.
- HP read-only evidence (08.11., regdump, no write): BCS ring registers `0x22030..0x2203c` = 0, `MODE 0x2229c` = 0, `GDRST` = 0, GT forcewake request `0xa188` = `0x00010000`, ack `0x130044` = 0: the GT is asleep without forcewake, matching the model's start state.
- Not done: no kernel word yet (needs a GGTT range for ring/context/HWS pages, a mmio.fi write-policy extension for the engine registers and the Boss at the HP). Unverified on silicon: the context image layout and whether the BCS accepts a restore-inhibited image.

## 10. Phase 3b: PPGTT page tables for the render ring (20.11.2026, host model only)

- Why: the render ring cannot run client batches on the GGTT, because a GGTT batch can address every mapped page. A per-client PPGTT confines the 3D unit to pages the kernel mapped.
- `lib/gpu/intel/ppgtt.fi`: Gen8/9 3-level address space for the legacy 32-bit descriptor (`DESC_LEGACY_32B`): 4 page directories (one per PDP register) x 512 PDEs x 512 PTEs = 4 GiB, 4 KiB pages. Tables come from a caller-owned page pool (identity address, no allocator callback); creation takes 7 pool pages (scratch page, scratch PT, scratch PD, 4 PDs).
- Encodings from Linux 6.12 `gen8_ppgtt.c`/`intel_gtt.h`: PTE = `addr | PRESENT(1) | RW(2) | PPAT`, PPAT uncached `0x18` (PWT|PCD), write-through `0x10` (PCD), write-back `0x80` (PAT); read-only clears RW; PDE = `addr | PRESENT | RW | PWT | PCD`. Physical mask bits 38:12.
- Unmapped entries always point to the scratch hierarchy (never zero), so a stray GPU access hits a harmless page instead of a fault. `map` refuses an occupied PTE (`P_EXISTS`), `unmap` restores the scratch PTE, a full pool returns `P_NOMEM` without touching the PDE.
- `audit(st, allowed)` walks every non-scratch PDE/PTE and counts entries that leave the pool (PDE), are not present, are not accepted by the `allowed` callback, or expose a page-table page as data. This is the confinement check a kernel can run before submitting a client context.
- `ctx_set_pdps` writes the 4 PDP UDW/LDW pairs into the logical-context image at the Linux dword indices (`CTX_PDP3_UDW` 37 ... `CTX_PDP0_UDW` 49, LDW = UDW + 2); the oracle checks them against the register offsets `lrc.init_xcs` placed in front of each slot (`base + 0x270 + n*8 (+4)`).
- Gate: `tools/intelgpu/ppgtt.fi` (90 promises) + 30 mutants in `tools/intelgpu/run.sh`. NOT measured: real PPGTT walks on HD 620, 64-bit (4-level) mode, PDP upper dword for pool addresses above 4 GiB (the model pool is below 4 GiB), TLB invalidation after `unmap` (needs a ring flush before reuse).

## 11. Blitter on a PPGTT, `/proc/gpu` kind intel (29.11.2026)

- HP evidence (22.11., build 6925): three BCS submits finish (fence ok, 0 hangs/resets/errors) but no pixel arrives (`blit_status=6`). Cause hypothesis: `XY_COLOR_BLT`/`XY_SRC_COPY_BLT` have no "use GGTT" bit, so their addresses go through the context's PPGTT; the image carried PDP = 0 (not present), a stray GPU access is dropped while `MI_STORE_DWORD_IMM | MI_USE_GGTT` (seqno) and `MI_FLUSH_DW | USE_GTT` still work. Linux never runs an execlist context without PDPs either.
- `kernel/drv/gpu/intel/igppgtt.fi`: builds a `ppgtt` address space in a 16-page pool below 1 GiB (identity mapped), maps the back buffer pages at the same virtual addresses as their GGTT offsets (uncached PTEs, so GPU writes land in RAM), writes the four PDPs into the context image after `engine.setup` (`ctx_set_pdps`) and flushes the pool. `/proc/intelgpu` (word `intelgpublit`): `ppgtt_status` (4 = ok), `ppgtt_pool`, `ppgtt_mapped`, `ppgtt_bad` (audit: entries leaving the back buffer), `ppgtt_pdp0`. `blit_status=8` = PPGTT build failed.
- If the readback still fails with the PPGTT in place, `gpu_fault`/`gpu_tlb`/`bcs_acthd` (already printed on total failure) tell fault versus cache.
- `kernel/drv/gpu/intel/igstat.fi`: software ring-busy accounting around `fill_rect`/`copy_rect` (TSC cycles). `/proc/gpu` reports `kind 3`, `name intel` as soon as the Intel driver is bound (`probe.result() == R_OK`), and `util_pm` (per mille over the window since the last read, `util_src 3`) only while the blitter is ready, else `-1`.
- 29.11. HP trial of feed 7266 (`1d1ba23`, words `intelgpu intelgpuflip intelgpublit` on the update entry) died three times at boot in `usbbind.hub_waiting` (`hub_wait` had 4 slots, `MAX_DEV` is 6): not a GPU fault, osboot fell back to slot 1 as designed. Fixed in the same change.

## 12. Vblank frame counter (02.12.2026)

- `kernel/drv/gpu/intel/igvblank.fi` (stage before `igflip.stage`, only with `intelgpuflip`): reads `PIPE_FRMCOUNT_A` (0x70040, read-only), waits four frames with `vblank.wait_frames` and derives the refresh period from the TSC. `/proc/intelgpu`: `vbl_status` (2 = ok, 1 = counter stuck, 0 = not sampled), `vbl_start`, `vbl_frames`, `vbl_period_us` (about 16667 at 60 Hz).
- `lib/gpu/intel/vblank.fi`: `elapsed_frames` (wrap-safe) shared by `wait_frames` and the driver; oracle checks plain, wrapped and empty spans.
- Not done: vblank IRQ (IMR/IER/IIR/master enable) is still model-only, no interrupt handler is registered. Needs the HP to confirm the pipe A counter ticks before the IRQ path is worth wiring.

## 13. Gen11/12 display flip and native default policy (06.12.2026, host + QEMU only)

- Ids: `lib/gpu/intel/idsgen12.fi` from Linux `include/drm/intel/pciids.h` (master, 06.12.2026): ICL 8a50-8a5d/8a70/8a71 (15), TGL 9a40 9a49 9a59 9a60 9a68 9a70 9a78 9ac0 9ac9 9ad9 9af8 + RKL 4c80 4c8a 4c8b 4c8c 4c90 4c9a (17), ADL-S/P 4680.. 46c3 (26). Generation values: `GEN_ICL` 110, `GEN_TGL` 120, `GEN_ADL` 125. Surface Laptop 4 `8086:9a49` is TGL.
- Register facts checked against Linux (`skl_universal_plane_regs.h`, `intel_display_regs.h`): plane 1 registers keep the Gen9 offsets (CTL 0x70180, STRIDE 0x70188, SIZE 0x70190, SURF 0x7019c, SURFLIVE 0x701ac) plus 0x1000 per pipe; transcoder timing 0x60000 + 0x1000 per transcoder A-D, DDI_FUNC_CTL 0x60400 + 0x1000, TRANSCONF 0x70008 + 0x1000, ENABLE bit 31; gen 12 has no eDP transcoder (the Gen9 eDP map 0x6f000/0x7f008/0x6f400 stays for SKL/KBL only); PLANE_CTL format field is bits 27:24 on Gen9 and 27:23 on Gen11+ (XRGB8888 = field 4 / 8, both = bit 26), tiling bits 12:10, rotation bits 1:0, horizontal flip bit 8, render decompression bit 15, media decompression bit 4 (TGL+); stride field bits 11:0.
- `lib/gpu/intel/dispmap.fi`: probe selects the Gen9 eDP map or, on Gen11+, the first pipe with DDI function, transcoder and plane 1 all enabled (`pipe=` in `/proc/intelgpu`, 255 = none). `mmio.fi` write allowlist, `flip`, `dbuf`, `snap`, `modeset` and `igflip` read their registers through it. Gen9 values are unchanged (oracle checks).
- `lib/gpu/intel/scanout.fi`: the flip path now refuses (`flip_status=3`) unless the firmware plane is enabled, linear, XRGB8888, unrotated and uncompressed (HP value 0x84000000 passes), because a linear back buffer on a tiled scanout would show garbage.
- Gen11/12 limits: display flip only. No engine/blitter/PPGTT (`nativepolicy.may_drive_engines`), no same-mode apply (`igmode` refuses, DPLL/clock registers are Gen9 only), the snapshot skips the Gen9 clock decode (pclk 0). EDID over AUX stays opt-in (`intelgpuedid`): the Gen9 AUX control word works for a DPCD native read on the Surface (section 14), the I2C-over-AUX EDID read is not measured.
- Default policy: `lib/gpu/intel/nativepolicy.fi`. `default_on` is true only for ids in `PROVEN_DEVICES` (count 1 since 12.12.2026: 9a49, section 17; 0 when this section was written). Binding, GGTT and the back-buffer hook then start without a boot word; `intelgpuoff` forces the UEFI framebuffer and overrides every other intelgpu word. Fallbacks that exist: `dbuf.setup` refuses unless the GGTT readback proves the front buffer; `flip_checked` polls SURFLIVE and rolls back; `backbuf.commit` retries twice, then copies the drawn buffer into the front and detaches the hook.
- Proof status: host oracles (`tools/intelgpu/gen12.fi`, mutants `g12_*`) and QEMU boots (no Intel GPU there). Register state of the Surface firmware measured read-only on 11.12.2026 (section 14); the flip, back-buffer and cursor code themselves have NOT run on silicon (Surface build 6db3c4d9 contains this code but boots without an intelgpu word, `/proc/intelgpu = off`; the HP still runs an old build).
- To enable on a device after a real run: boot with `intelgpu intelgpuback`, read `/proc/intelgpu` (`pipe=`, `flip_status=7`, `back_mode`, `back_presented` growing, `back_offs=0`, `vbl_status`), then add the id to `PROVEN_DEVICES` and raise `PROVEN_COUNT`.
- Open: hardware cursor (cursor plane register offsets not verified here), vblank IRQ pacing, Gen12 AUX/EDID, Gen12 engines.

## 14. Surface Laptop 4 firmware state (Tiger Lake, measured read-only 11.12.2026)

Device `00:02.0 8086:9a49`, kernel build 6db3c4d9 (already contains section 13), no intelgpu boot word. Read with `/bin/regdump 00:02.0 0 <off> <n>` (no `--write`), decoded against Linux 6.12 i915. Gate: `tools/intelgpu/surface.fi` (22 promises, mutants `sf_*`) runs the section 13 code on this exact image.

| Item | Register / value | Meaning |
|---|---|---|
| Panel | EDID from the bootloader (`/proc/cmdline`): Sharp `LQ150P1JX51`, DTD 272.75 MHz | 2496x1664, total 2656x1712 (59.98 Hz), same timing as the transcoder readback |
| Transcoder | no eDP transcoder; DDI_FUNC_CTL_A 0x60400 = `0x8a000102`, TRANSCONF_A 0x70008 = `0xc0000024` | DDI A (port select bits 30:27 = 1), DP SST, 8 bpc, 2 lanes, pipe A running |
| Timing | 0x60000.. = `0a5f09bf 0a5f09bf 0a0f09ef 06af067f 06af067f 068c0682`, PIPESRC `0x09bf067f` | 2496/2544/2576/2656 x 1664/1667/1677/1712 |
| Link | LINK_M/N 0x60040 = 331017 / 524288, DATA_M/N = `0x7e7938e3` / `0x800000` | with the EDID clock the symbol clock is 432 MHz: eDP 1.4 intermediate rate 4.32 Gb/s x 2 lanes. Gen12 has no DPLL_CTRL1, so `snap` keeps pclk 0 |
| DP_TP_CTL | moved to the transcoder block: 0x60540 = `0x80040300` (the Gen9 offset 0x64040 reads 0) | `snap` still reads 0x64040 on Gen12, so `dp_tp_ctl_a` is 0 there (cosmetic) |
| AUX | idle `AUX_CH_CTL_A` 0x64010 = `0x0c30023f`; live DPCD read (the only register writes of this night: data0 0x64014 = `0x9000000f`, ctl = `0xfe40023f`, then write-1-to-clear ack and the idle control bits restored) | reply ctl `0x6d10023f` = DONE, 17 bytes, ACK; DPCD 0x000..0x00f = `14 14 c2 41 00 10 01 c0 02 00 00 00 1f 0b 80 00`: eDP 1.4, max 5.4 Gb/s, 2 lanes, enhanced framing, TPS3. The Gen9 send word works unchanged on Gen12 (first try, no retry); the I2C-over-AUX EDID read was not run |
| Plane 1 | CTL `0x84000008`, STRIDE 156 (x64 = 9984 B), SIZE `0x067f09bf`, SURF 0 | XRGB8888 (27:23 = 8), linear, whole pipe; bit 3 is set by the firmware and is not part of any refusal mask |
| GGTT | PTE0 = `0x9c800001`, contiguous to index 4063 (read) | framebuffer at phys 0x9c800000, GGTT offset 0, PTE = phys \| 1 as on Gen9 |
| Cursor | CUR_CTL/BASE/POS 0x70080.. = 0, **CUR_BUF_CFG_A 0x7017c = 0**, CUR_WM_A_0..7 0x70140.. = `0x4007` (no enable bit) | the firmware allocated no cursor DDB and enabled no cursor watermark: `hwcursor.ddb_blocks` = 0 refuses the hardware cursor, which is correct here |
| DDB | PLANE_BUF_CFG_1_A 0x7027c = `0x02a90000`, plane 1 WM0 `0x8000802b` | plane 1 holds blocks 0..681. A hardware cursor needs a cursor DDB range, an enabled cursor WM level 0 and a smaller plane 1 range (i915 `skl_ddb_allocate` / watermarks), not just CUR_CTL |
| PSR | PSR1 0x60800 = `0x00100001`, PSR2 0x60900 = `0x00004811` | both off (bit 31 clear); no driver guard yet (PSR on would hold the old frame after a flip) |
| DMC | program memory 0x80000 = `0x0c004040`, DC_STATE_EN 0x45504 = 0 | firmware loaded the DMC, no DC states: nothing to load for a display-only driver |
| Clocks | DPLL0_ENABLE 0x46010 = `0xcc000000`, CDCLK_CTL 0x46000 = `0x00380158`, power wells 0x45400/4 = `0x55` / `0xff` | combo PLL enabled + locked; not decoded |
| Vblank | PIPE_FRMCOUNT 0x70040 advances (`0x3b4f` -> `0x3b77` between two reads), FLIPCOUNT 0x70044 = 2, DE_PIPE_A IMR/IIR/IER = `0xfffffffe` / 1 / 0 | `igvblank` polling should read ok |
| IOMMU | `/proc/dmar`: the iGPU has its own DRHD (base 0xfed90000, scope `pci:00:02.0`), `translation=off`, RMRR 0x9c000000..0xa03fffff for the iGPU (contains the framebuffer at 0x9c800000) | no DMA remapping for the display engine: a back buffer in system RAM is reachable. Reads of `/proc/frames`, `/proc/bootwords`, `/proc/bench`, `/proc/drivers` and `/boot/osboot.cfg` ran into the 150 s remote timeout on the Surface (not investigated; use `/bin/lspci`, `/proc/cmdline`) |
| Engines | BCS 0x22030.. = 0, FORCEWAKE_GT 0xa188 = `0x00010000` | idle; Gen12 engine submission stays off (`nativepolicy.may_drive_engines`) |

Trial recipe (device lock `/root/jarvis/data/surface-device.owner`; build 6db3c4d9 or newer, boot words only, no feed change): `intelgpu intelgpuedid` first (`/proc/intelgpu`: `gen=120`, `pipe=0`, EDID ok), then add `intelgpuflip` (checked flip to a marked back buffer and back; `flip_status=7`), then `intelgpuback` (desktop draws into the back buffer; `back_presented` grows, `back_offs=0`, `vbl_status=2`), take a screenshot, compare the frame time with and without. The hardware cursor stays off in this first run (`ddb_blocks` = 0 refuses it); a later trial adds `intelgpuddb` (section 15). Before declaring a device proven add its id to `nativepolicy.PROVEN_DEVICES`.

One-shot trial entry at the Surface (run 11.12.2026, results in section 16): `/bin/` has `sh echo cp mv cat head tail grep wc find mount umount sync` but no `sed`, `printf`, `tee`, `dd`; this `grep` takes a pattern and a file only (no `-n`, `-w`, `-x`); a reply above about 2 KB stalls the bridge for 150 s (`/proc/cpus`, `/proc/frames`, `/proc/bootwords`, `osboot.cfg`), so write output to `/tmp` with `/bin/sh -c "<cmd> > /tmp/x &"` and read slices below 1.5 KB. Steps: take the device lock; `/bin/sh -c "echo unlock nvme0 > /dev/wlock"` (the write lock is per disk), `/bin/mount /dev/nvme0p2 /sysesp vfat`; read `/sysesp/osboot.cfg` in slices; `/bin/cp /sysesp/osboot.cfg /sysesp/osboot.orig`; build the new file on the server (the original, one extra entry `Osum (GPU trial)` = the cmdline of the default entry + `safeauto intelgpu intelgpuedid intelgpuflip intelgpuback`, `default N` = index of that entry, a single digit) and put it on the device with `remote_write` to `/tmp/osboot.new`, then `/bin/cp /tmp/osboot.new /sysesp/osboot.cfg`; `/bin/sh -c "echo 0 > /sysesp/osboot.try"`; `/bin/umount /sysesp`, `/bin/sh -c "echo lock all > /dev/wlock"`; reboot. osboot counts every try of a non-first entry (limit 2, then entry 1 boots again); `safeauto` makes the boot after a hang a safe boot that strips the `intelgpu*` words; `/proc/safe` `crumb=` names the stage that hung. Afterwards restore `osboot.orig` and `osboot.try` the same way. Build 116847a1 on the Surface already contains stages edid/flip/back, so no feed change is needed; `intelgpuddb` (section 15) needs a build that contains it.

## 15. Cursor DDB and level 0 watermark on Gen11+ (11.12.2026, host + QEMU only)

- Problem (section 14): the Surface firmware leaves `CUR_BUF_CFG_A` = 0 and no cursor watermark level enabled. Measured the same night: `PLANE_WM_1_A_0..7` (0x70240) = `8000802b 0000802b 00004007 x6` (only level 0 is on: 43 blocks, 2 lines), `CUR_WM_A_0..7` (0x70140) = `00004007` x8, `DBUF_CTL_S1/S2` (0x45008 / 0x44fe8) = `c060c000` (both slices powered), plane 1 DDB `0x02a90000` = blocks 0..681.
- Rule (`lib/gpu/intel/curddb.fi`, port of i915 `skl_cursor_allocation`, `skl_wm_method1/2`, `skl_compute_plane_wm`): one active pipe gives the cursor 32 blocks (the whole 64x64x4 buffer). The range is cut from the END of plane 1's firmware range, never from blocks the firmware did not give to plane 1 (the slice power state of the rest is not proven): plane 1 `[0,682)` -> `[0,650)`, cursor `[650,682)`. Register encoding: END is inclusive (`end - 1`), so the Surface values are plane 1 `0x02890000` and cursor `0x02a9028a`.
- Level 0: `EN | lines << 14 | blocks`. There is no pcode mailbox in the driver, so the memory latency is calibrated from the firmware itself: plane 1 level 0 has 2 lines, and the largest latency that still rounds up to 2 lines is `2 * 2656 * 1000 / 272750 = 19 us`. With that, method 2 gives 2 lines x 2 blocks, `blocks = 4 + 1 = 5`, `min_ddb = 6 <= 32`: cursor level 0 = `0x80008005`. A 1 line plane level (9 us) takes the method 1 branch (`0x8002c016`, 22 blocks), a latency whose level does not fit 32 blocks refuses (`cursor_plan=8`).
- Refusals (`cursor_plan=`): 2 no MMIO, 3 cursor already has a range (HP, nothing to do), 4 plane 1 range <= 32 blocks, 5 plane 1 level 0 off (nothing to calibrate from), 6 an enabled plane 1 level needs more than the shrunk range (`blocks + 10 %`), 7 no pixel clock or htotal (needs the EDID read, `intelgpuedid`), 8 cursor level 0 does not fit, 9 more than one lit pipe.
- Order (`kernel/drv/gpu/intel/igcurddb.fi`, opt-in boot word `intelgpuddb`, only with `intelgpuback`): write the shrunk plane 1 range, re-arm with the programmed `PLANE_SURF`, wait two frames (`PIPE_FRMCOUNT`), read back, then write `CUR_BUF_CFG` + `CUR_WM_A_0`; the cursor is armed later by the `CUR_BASE` write in `hwcursor.enable`. Any timeout or readback mismatch writes the firmware values back (cursor first, then plane 1) and leaves the software cursor. The DDB registers are in the `mmio` write allowlist only while this runs (`permit_ddb` / `forbid_ddb`).
- `/proc/intelgpu`: `cursor_alloc=` (0 off, 1 word missing, 2 no panel timing, 3 plan refused, 4 firmware range kept, 5 allocated, 6 firmware ranges restored, 7 restore attempted but a readback differs), `cursor_plan=`, `cursor_wm=`, `cursor_ddb=` (raw `CUR_BUF_CFG` after the attempt), `cursor_status=` (5 ready, 6 no DDB).
- Gate: `tools/intelgpu/surface.fi` (58 promises on the real image: the plan, the three latency branches, every refusal, the write allowlist) with 25 mutants `cd_*` in `tools/intelgpu/run.sh`; boot word variant `ddb` in `tools/intelgpukernel/run.sh`. NOT run on silicon: the order and the double-buffer latch of `PLANE_BUF_CFG` / `CUR_BUF_CFG` are taken from the i915 flow (`skl_commit_modeset_enables`), the underrun behaviour of a wrong level 0 is unknown.

## 16. Surface boot trial 1 on silicon (11.12.2026, build 116847a1, words `safeauto intelgpu intelgpuedid intelgpuflip intelgpuback`)

- Result: first native Gen12 run. `/proc/gpu` `kind 3 name intel` (was `fb`); `/proc/intelgpu`: `gen=120`, `pipe=0`, `plane_ctl=0x84000008`, `edid_status=ok`, `flip_status=7`, `flip_pages=4056`, `back_mode=1`, `back_alias=4` (no WC alias window), `back_wc=0`, `back_flush=0` (meaning of this combination not checked), `vbl_status=2`, `fallback_reason=none`, `cursor_status=6` (software cursor, no `intelgpuddb`). 24 min up: `back_presented` 66 (32 s) / 168 (7.5 min) / 1188 (24 min), `flip_count` = presented + 1, `flip_rollback=0`, no GOP fallback, `/proc/safe` clean.
- Hardware cross-check (`/bin/regdump 00:02.0 0 <off> <n>`): `PLANE_CTL_1_A` 0x84000008, `PLANE_SURF` 0, `PIPE_FLIPCOUNT` 0x70044 = 1156 (follows the driver flip count), `DE_PIPE_A_ISR` 0 (no underrun bit), PSR1 / PSR2 still off (`0x00100001` / `0x00004811`), `PLANE_BUF_CFG_1_A` 0x02a90000 and `CUR_BUF_CFG_A` 0 unchanged (no DDB write without the word).
- vblank: `vblank_count` 7123 -> 11485 in 72.8 s = 59.9 Hz (EDID 59.98 Hz). `vbl_period_us=14840` is calibrated from 4 frames and 11 % short of 16672: not usable for pacing.
- Scanout proof: `scan_page=1` (front), `scan_surf=0`, `scan_colors=16` (a rendered desktop is scanned). All five reads fell on an even `back_presented`; the ping-pong at an odd count is NOT shown yet (read `scan_surf` then).
- Present cost: `back_sync_cyc_avg` 1.34 M cycles = 0.45 ms (2,995,575 cycles per ms), max 2.5 ms, 123-129 k lines (~8 MB) counted per present in `back_sync_lines` (whether that is a real flush is not checked). One outlier: `back_sync_cyc_max` 3,107,050,314 cycles = 1.04 s for a single present, somewhere between minute 8 and 24 while the ESP was written and `fetch` ran; cause open (suspect a lock held by the presenting core).
- CPU path before (same build, `intelgpu: off`): `fb_write_mbs` 8225, `fb_copy_mbs` 8964; idle `frames.presents` 3.2/s vs 3.5/s in the trial, CPU 0-1 % in both. Idle shows no measurable difference and there is no load comparison (bridge screenshot and input replies stall, `presentlog` wrote no present lines, `/bin/ps` and `taskmgr` output stall the bridge). The default policy stays off (`PROVEN_DEVICES` empty).
- Not run: `intelgpuddb`. Build 116847a1 has no curddb; the kernel built from main (12.2 MB, `build-kernel.sh --stufe 0 --product`) could not be delivered with `/bin/fetch` (random disconnects at 0.3 / 11.3 / 1.4 MB, `-b` resume returned 0 bytes, of the first 9 one-MiB pieces checked, 4 arrived complete). Next: OTA dev feed (all devices) or pieces of 256 KiB, then read `cursor_alloc` / `cursor_plan` / `cursor_wm` and `PLANE_BUF_CFG_1_A` / `CUR_BUF_CFG_A` / `CUR_WM_A_0` with `regdump`.
- Device facts: the ESP `osboot.cfg` is 453 B (entries `Osum` = `/EFI/xoffi/osum.mb`, `Osum (update)` = `osum-b.mb`); the trial entry is a third entry with `default 3` and `osboot.try` 0, back-out = copy `osboot.orig` back. The device console takes about 8 words per command, `sh -c` has no `>>`, `/bin/sync` is the account sync tool, `/tmp` on the Surface is persistent.

## 17. Native default for the Surface Laptop 4 and the task manager GPU page (12.12.2026)

- Decision (boss, 12.12.): the GPU stays on after a normal restart. Not a boot-word entry but the kernel policy: `nativepolicy.PROVEN_DEVICES = [0x9a49]` (boot trial 1, section 16: 24 min, flip_status=7, 1188 flips, vblank 59.9 Hz, no fallback). A boot entry would depend on a hand-edited `osboot.cfg` per device and does not survive a reinstall.
- Safety net: `nativepolicy.default_active(vendor, device, fallback_armed, safe_boot)`. The default only runs when `safeauto` is on the command line (the crumb of a hanging boot is recorded) and never in a safe boot. Reason: `safefilter` strips boot WORDS, a policy default has no word to strip, so without the second condition the GPU would bind again in the fallback boot. A GPU crumb then gives `LEVEL_GPU` (`M_SAFE` on) and the next boot runs on the firmware framebuffer. `intelgpuoff` still wins over everything.
- The default runs exactly the trial combination: bind + EDID (`probe.edid_wanted` follows the default) + checked flip + back buffer. Not part of it: `intelgpuddb` (hardware cursor), engines, blitter.
- Gates: `tools/intelgpu/run.sh` (`gen12.fi` policy promises, mutants `g12_proven`, `g12_armed`, `g12_safeboot`). The QEMU gate has no Intel GPU, so the kernel decision is covered by the pure function, not by a boot.
- Task manager GPU page (`kernel/user/taskmgr/tkgpu.fi`, model `kernel/user/tmgpumodel.fi`, gate `tools/tmgpu/run.sh` + `tools/taskmgr2/gpucheck.py`): `/proc/gpu` gained `gpu0.mem_kind` (0 framebuffer, 1 dedicated, 2 shared) and `gpu0.name` is the family name (`Intel Iris Xe (TGL)`); the framebuffer keeps `name fb`, kind 0, and the page shows "Firmware framebuffer (no GPU acceleration)". A used/total bar only exists for dedicated memory; a framebuffer or shared pool shows one value. Utilization on a display-only Intel part: share of time outside RC6 (`gpu0.util_src 4`, `igstat.rc6_busy_pm`, counter 0x138108, 1.28 us per count), only when the RC6 enable latched (`rc6=1`) and the counter moved during the window (a frozen counter, as on the Surface 12.12.2026 with the GT stuck in RC0, is `--`, not 100 %); else `--` with an explanation line. Frames/s: delta of `gpu0.frames` over at least 1 s.


## 18. HP boot trial on silicon (12.12.2026, build 8562 f0dff8e, words `safeauto intelgpu intelgpuedid intelgpuflip intelgpuback`)

HP HD Graphics 620 (KBL, `8086:5916`), one-shot `Osum (GPU trial)` entry in `osboot.cfg` (recipe of section 16, ESP `/dev/sda1`).
- Run: boot at 16:05 UTC, measured until uptime 3326 s and later (> 60 min). `/proc/safe` safe=0 fails=0 crumb=0, `/proc/gpu` kind 3, `flip_status=7`, `flip_rollback=0`, `fallback_reason=none`.
- Counters grow: `flip_count` 5318 -> 6513 (uptime 2732 s -> 3330 s), `back_presented=6958`. Register cross-check `PIPE_FLIPCOUNT` (0x70044, `regdump 00:02.0 0 70044 1`) 0x1e0b -> 0x1e95, i.e. the hardware counts the flips too.
- Not tested: hardware cursor (`intelgpuddb`), Gen9 blitter, touch.
- Decision: `nativepolicy.PROVEN_DEVICES = [0x9a49, 0x5916]`; same safety net as section 17 (`safeauto` armed, never in a safe boot, `intelgpuoff` wins).
- Why the HP showed `flip_status=0` after OTA 8569 (12.12.): `bootconf.arm` kept an existing entry B untouched, and the HP's entry B was a stale copy (old words, no `safeauto`). Every OTA trial boot therefore ran without `safeauto`, and after `ota confirm` the running kernel kept those words until the next restart. Fixed in `bootconf.arm` (entry B is rebuilt from entry 1 on every arm; gate `bootconf` case `staleb`). After a plain restart (entry 1) the HP showed `flip_status=7`, `default=1`. The Surface was not affected (`safeauto` in both entries, `flip_status=7`).

## 12. GPU page: display load, engines, frame time (13.12.2026)

- Problem: on the Surface (TGL) the RC6 residency counter 0x138108 is frozen (value unchanged between reads, `RC6_CONTROL` 0x88040000 latched, `GT_CORE_STATUS` 0x138060 RC0, forcewake ack 0, `POWERGATE_ENABLE` 0xA210 = 4), so the RC6 share cannot be a load figure there. The cause of the frozen counter is not found; coarse power gating (not written by `rc6.fi`) is the first suspect.
- New honest sources, all cumulative counters in `/proc/gpu` (`kernel/fs/procfs/pfgpu.fi`), deltas taken by the reader (`kernel/user/tmgpuwin.fi`, window >= 1 s):
  - `gpu0.comp_n`, `gpu0.comp_us`, `gpu0.comp_us_max`, `gpu0.comp_slow`: the compositor's own frame statistics (`wmpresent.frame_us_*`, time from compose start to present end per composite). Valid on every display backend. Share = `comp_us` delta / wall time, labelled "Utilization (display)" in the task manager, used only while the GPU has no counter of its own (`tmgpumodel.load_pm`). Frames/s = `comp_n` delta (`gpu0.frames` stays 0 on the flip path), frame time = mean composite time.
  - `gpu0.eng_n`, `gpu0.eng_render|copy|video|enhance`: sampled busy counts of the four engines (`RING_MI_MODE` bit 9 clear = busy, `igengine.fi`). On TGL all four read 0x200 (idle) at rest. They show what the hardware executes, not what the compositor costs: the compositor draws on the CPU, so the engines stay near 0 apart from blits.
  - `gpu0.gen_x10`, `gpu0.device_id`: driver identity line (generation, build id from `/proc/version`).
- Shared memory: used = scanout buffer bytes (`gpu0.vram_used_bytes`), limit = half of the installed RAM (`tmgpumodel.shared_limit_bytes`, Windows convention); only with a real limit does the page draw a used/limit bar.
- Gates: `tools/tmgpu/run.sh` (window math + mutants), `tools/intelgpu/engidle.fi` (engine blocks, idle bit, 5 mutants).

## 19. Gen12 engines: plan and the Tiger Lake blitter path (16.12.2026; E1b ran on the Surface the same day, section 19.2)

Goal (boss, 16.12.): the Surface Laptop 4 (Iris Xe, TGL `8086:9a49`) must stop doing all drawing and compositing on the CPU. Live state of build 8733: `/proc/intelgpu` `gen=120 pipe=0 flip_status=7 rc6=1 hw_cursor=0`, `/proc/gpu` `eng_render/copy/video/enhance 0`, `comp_us_max 14242`, idle CPU 18-26 %, SAM peak 54 C (target <= 42 C). Before this section Gen12 drove only the display (flip, back buffer, RC6, idle sampler); `nativepolicy.may_drive_engines` refused every engine.

Sources compared (Linux master, `drivers/gpu/drm/i915/gt/`): `intel_lrc.c` (`gen12_xcs_offsets`, `lrc_descriptor`, `init_common_regs`, `init_ppgtt_regs`), `intel_execlists_submission.c` (`enable_execlists`, `write_desc`, `execlists_submit_ports`, `reset_csb_pointers`, ccid), `intel_engine_regs.h` / `intel_gt_regs.h` (`RING_EXECLIST_SQ_CONTENTS 0x510`, `RING_EXECLIST_CONTROL 0x550`, `GEN11_GFX_DISABLE_LEGACY_MODE`, `GEN11_GRDOM_BLT`), `intel_uncore.c` (`__gen12_fw_ranges`), `gen8_engine_cs.c` (`gen12_emit_flush_xcs`), `intel_migrate.c` (`emit_copy`, `emit_clear`), `intel_gpu_commands.h`. Intel PRM (TGL, vol. 2a command reference, vol. 7 memory views) was not available offline: every value below is from the i915 source, not from the PRM.

| Topic | Gen9 (HP, proven for fences) | Tiger Lake as i915 does it | Our code |
|---|---|---|---|
| Submit | `ELSP` 4 writes (0x230) | `ELSQ`: two ports of (lower, upper) at `base+0x510`, then `EXECLIST_CONTROL (0x550) = LOAD` | `elsp.submit_elsq` |
| Mode | `RUN_LIST_ENABLE` bit 15 set | `GEN11_GFX_DISABLE_LEGACY_MODE` bit 3 set (no run-list bit), `HWSTAM = ~0` | `engine.enable_gen12` |
| Status buffer | MMIO `0x370`, 6 entries, pointer `0x3a0` | in the status page: entries from dword `0x10` (12 x 8 B), write pointer dword `0x2f`; `CONTEXT_STATUS_PTR = 0xffff0b0b` at reset | `elsp.drain_hwsp`, `reset_hwsp` |
| Context image | `gen9_xcs_offsets`, 69 dwords | `gen12_xcs_offsets`, 53 dwords: LRI with `MI_LRI_LRM_CS_MMIO` (bit 19), 13 + 9 registers, closed by `MI_BATCH_BUFFER_END | 1`; no save-inhibit bits | `lrc.init_xcs12` |
| Descriptor | `lrca | VALID | PRIV | 32b(0x8) | id << 32` | 64-bit mode `0x18`, SW ctx id bits 47:37, engine class bits 63:61 (copy = 3), instance bits 53:48 | `lrc.descriptor12` |
| Address space | 3 level, 4 PDP registers, 32 bit | 4 level only: PML4 address in PDP0, other PDPs ignored | `ppgtt4` (PML4 -> PDP -> the 4 PDs of `ppgtt`) |
| Engine reset | `GDRST` bit 3 | `GEN11_GRDOM_BLT` bit 2 (bit 3 is the GuC domain) | `engclass.bcs12` |
| Forcewake | GT well `0xa188` / ack `0x130044` | same; `__gen12_fw_ranges` puts `0x22000-0x23fff` in `FORCEWAKE_GT` | unchanged |
| Copy | `XY_SRC_COPY_BLT` (0x53) with ROP | `GEN9_XY_FAST_COPY_BLT` (0x42), no ROP, same 10 dwords (`emit_copy`, ver 12.00) | `blt.copy_fast` |
| Fill | `XY_COLOR_BLT` | same command (`emit_clear`, ver < 12.55) | unchanged |
| Flush | `MI_FLUSH_DW` + GGTT scratch address | `STORE_INDEX | OP_STOREDW`, address = `LRC_PPHWSP_SCRATCH_ADDR` (0xd0) in the context's own status page | `blt.flush12` |
| GuC | none | not needed: execlists stay supported on TGL; no firmware load planned | - |

Stages (each merged on its own, default off behind the boot word `intelgpublit`, crash net = `safeauto` + the `S_BLIT` crumb):
- E0 plan (this section, roadmap group "GPU/Grafik" r1776-r1781).
- E1a Gen12 BCS driver path + host model (done, section below). E1b silicon trial on the Surface: `intelgpublit` must reach `blit_status=7`, `blit_verified=1`, `blit_hangs=0`; only then add a `PROVEN_ENGINE_DEVICES` list (the engines never default on without it).
- E2 compositor on the BCS: window moves, scrolls and solid fills inside the back buffer (source and destination both GPU-visible) are the clear wins; composing window buffers needs the sources mapped in the PPGTT and flushed from the CPU caches first, which can cost more than the memcpy it replaces. Measure `comp_us`, `comp_us_max`, idle CPU and the SAM temperature before and after on the Surface; CPU fallback on `S_HUNG`, `S_DEAD`, `B_REJECT` is mandatory (`igblit.fill_rect`/`copy_rect` return codes).
- E3 render engine (RCS): Gen12 render context (`gen12_rcs_offsets`, 14 pages), `PIPE_CONTROL` flushes, MOCS table (`GEN12_GLOBAL_MOCS` 0x4000), 3D state + EU kernels for a textured quad (roadmap r28; `tools/gpueu` has an EU assembler). Honest estimate: several weeks of silicon iteration after E2; Vulkan/iris-class drivers are beyond that.

### 19.1 E1a: what the code does now

- `lib/gpu/intel`: `engregs`/`micmd` (Gen11+ registers and `MI_LRI_CS_MMIO`), `lrc` (`init_xcs12`, `descriptor12`), `elsp` (`submit_elsq`, `reset_hwsp`, `drain_hwsp`), `engclass.bcs12`, `engine` (`enable_gen12`, `Layout.gen12`), `submit` (picks ELSQ or ELSP and the matching status buffer), `blt`/`blit` (`blit_new12`, fast copy, flush12), `blitpool` (per-generation write allow-list: Gen12 never writes `ELSP` or `GDRST` bit 3), `ppgtt4`, `ids.uses_gen12_engines` (TGL only; ICL/ADL stay display-only).
- `kernel/drv/gpu/intel`: `igblit` selects the personality from `probe.gen_x10()`, `igppgtt` builds the 4-level space (pool 24 pages) and writes the PML4 into PDP0, `igprobe` no longer programs the Gen8 PAT registers (0x40e0/4) on Gen11+ and reads the Gen12 fault registers (`gpu_fault` = 0xcec4, `gpu_tlb` = 0xceb8/0xcebc), `mmio.permit_engine(gen12)`.
- Gate: `tools/intelgpu/engine12.fi` (130 promises) models the TGL blitter: ELSQ latch + load kick, context restore by executing the image's LRI list (a wrong layout, missing CS-MMIO flag or missing closing command hangs it), status buffer in the status page, 4-level page walk for every pixel and the PML4 taken from the restored PDP0 registers; 51 mutants `en12_*` in `tools/intelgpu/run.sh`. The Gen9 model `engine.fi` is unchanged (211 promises).
- Unverified on silicon (the first trial answers these; failure data lands in `/proc/intelgpu`: `blit_status`, `blit_engine`, `ppgtt_*`, `gpu_fault`, `gpu_tlb`, `bcs_acthd`, `bcs_ipehr`, `bcs_eir`): the status-buffer entry format (only used for statistics, never for completion), `XY_FAST_COPY_BLT` coordinate units, the PPGTT PTE cache bits `0x18` (index 3 of the PAT table the firmware left; i915 programs `GEN12_PAT_INDEX` itself), `MI_STORE_DWORD_IMM` with `USE_GGTT` from a PML4 context (i915 uses `MI_FLUSH_DW` store for breadcrumbs), the restore-inhibited blank image, and `HWSTAM`/`CONTEXT_STATUS_PTR` write order.
- Trial recipe: section 14 (device lock, one-shot entry with `safeauto intelgpu intelgpuedid intelgpuflip intelgpuback intelgpublit`, results via `/bin/cat /proc/intelgpu` into a file and `grep blit_|ppgtt_|gpu_|bcs_`). The trial needs a kernel containing this section's code on the device (OTA dev feed after a QEMU desktop boot).

### 19.2 E1b: first silicon run on the Surface Laptop 4 (16.12.2026, build 8759 `ed0ddb6`, word `intelgpublit`)

- Result: the Tiger Lake copy engine runs. `/proc/intelgpu`: `blit_status=7` (S_OK), `blit_engine=1` (ready), `blit_verified=1`, `blit_submits=4` (3 fills + 1 copy), `blit_rejects=0`, `blit_errors=0`, `blit_hangs=0`, `blit_resets=0`; `ppgtt_status=4` (S_OK), `ppgtt_pool=18` pages, `ppgtt_mapped=4056` (the whole back buffer), `ppgtt_bad=0`; `/proc/safe` `crumb=0` (no stage hung). The display path was unchanged by the word: `gen=120`, `flip_status=7`, `fallback_reason=none`, `rc6=1`, `back_presented` kept growing (316 at the read), `default=1`.
- Probe view: `probe_count=1`, `probe_attr=00`, `probe_view=1`: the first PTE attribute variant already read back correct pixels through CPU view A (`a=0x1f b=0x1f ra=rb=0x0100ffff`), so no PAT programming was needed (`pat_before=0x0000003b00000037`, `pat_after=0`, `pat_done=0`: the Gen8 PAT registers stayed untouched, `igprobe.program_pat` refuses Gen11+). `gpu_*` and `bcs_*` fault fields stay absent because nothing failed.
- Answers to the open questions of section 19.1: the PML4-in-PDP0 context image restores and the engine walks it (the fills and the copy hit the marker rows of the back buffer; `ppgtt_bad=0` for all 4056 mapped pages), `XY_FAST_COPY_BLT` coordinates and the copy verify, the `STORE_INDEX` flush into the context status page does not fault, the ELSQ + `EXECLIST_CONTROL` load kick starts the context, and the restore-inhibited blank image is accepted. The status-buffer entry format is still only used for statistics.
- Not proven yet: the hang -> engine reset (`GEN11_GRDOM_BLT`) -> CPU fallback path on silicon (`blit_resets` stayed 0; needs a deliberate hang hook), throughput of a large BCS copy against the CPU (`/proc/intelgpu` has no per-submit time yet), and any compositor use (E2). Engines never default on: the `PROVEN_ENGINE_DEVICES` list does not exist yet and is only added together with the CPU fallback proof.
- Cosmetic: `ppgtt_pdp0` prints a doubled prefix (`0x0x015ca000`).
- How the run was done (repeatable): `ota system apply bg` on the Surface (the fetch drops often and resumes; about 10 minutes for a changed overlay, `ota system status` needs 30-50 s meanwhile), then mount the ESP (`echo unlock nvme0 > /dev/wlock`, `/bin/mount /dev/nvme0p2 /sysesp vfat`), save `osboot.cfg` as `osboot.orig`, append only `intelgpublit` to the cmdline of the `Osum (update)` entry (the native default already provides flip and back buffer; `safeauto` was in the cmdline), unmount, `echo lock all > /dev/wlock`, `/bin/reboot`. After the bridge is back: `/bin/grep blit_ /proc/intelgpu` (also `ppgtt_`, `probe`, `pat_`, `gpu_`, `bcs_`; replies stay below 1.5 KB). Restore: copy `osboot.orig` back and remove it, `/bin/ota confirm` (the new build then stays), delete the device lock. Never grep `/proc/gpu` over the bridge (stalls for 150 s) and never print `Bridge.devices()` (190+ entries).
