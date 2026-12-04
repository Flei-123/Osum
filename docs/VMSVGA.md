# VMSVGA (VMware SVGA II) -- research note + integration map for the OrientOS driver

Status 16.10.2026: research done, driver `kernel/drv/gpu/vmsvga/vmsvga.fi` NOT written yet.
Goal: VirtualBox 7 with graphics controller "VMSVGA" (PCI 15ad:0405) and NO guest additions:
free resolution, update rectangles instead of full refresh, hardware cursor. VBoxVGA = Bochs VBE
(`kernel/gfx/vmode.fi`) stays the fallback.

HONESTY: only QEMU 7.2.22 (`-vga vmware`, `-device vmware-svga`) exists on the build server.
Everything marked [VBOX?] is from memory of the VirtualBox device and MUST be checked on a real VirtualBox.

## 1. Sources (read in this session)
- Register / FIFO / command numbers: Mesa `src/gallium/drivers/svga/include/svga_reg.h`
  (same numbers as Linux `drivers/gpu/drm/vmwgfx/device_include/svga_reg.h`).
- QEMU v7.2.0 `hw/display/vmware_vga.c` (what the emulator really implements).
- Local copies: /root/jarvis/data/projects_kb/orientos/reports/vmsvga-ref/

## 2. PCI and ports
- Vendor 0x15AD, device 0x0405, class 03:00 (QEMU). BAR0 = I/O (16 ports), BAR1 = framebuffer VRAM (memory),
  BAR2 = FIFO (memory; QEMU 64 KiB, VirtualBox bigger [VBOX?]).
- Ports (relative to BAR0): INDEX +0, VALUE +1, BIOS +2, IRQSTATUS +8. Access is 32 bit (`outl/inl`), and the VALUE
  port is UNALIGNED (+1): QEMU allows it explicitly (`.valid.unaligned = true`, min access 4).
- Register access = `outl(BAR0+0, index); inl/outl(BAR0+1, value)`. Needs PCI command bits IO + MEM (+ bus master not needed
  for FIFO-only use).

## 3. Registers (index: name)
0 ID, 1 ENABLE, 2 WIDTH, 3 HEIGHT, 4 MAX_WIDTH, 5 MAX_HEIGHT, 6 DEPTH, 7 BITS_PER_PIXEL, 8 PSEUDOCOLOR, 9 RED_MASK,
10 GREEN_MASK, 11 BLUE_MASK, 12 BYTES_PER_LINE, 13 FB_START, 14 FB_OFFSET, 15 VRAM_SIZE, 16 FB_SIZE,
17 CAPABILITIES, 18 MEM_START, 19 MEM_SIZE, 20 CONFIG_DONE, 21 SYNC, 22 BUSY, 23 GUEST_ID, 25 CURSOR_X, 26 CURSOR_Y,
27 CURSOR_ON, 29 SCRATCH_SIZE, 30 MEM_REGS, 32 PITCHLOCK, 33 IRQMASK, 34 NUM_GUEST_DISPLAYS, 35..40 DISPLAY_*
(topology), 45 TRACES. (24 was CURSOR_ID in old headers, DEAD in new ones; QEMU still takes it as CURSOR_ID.)
- Negotiation: write ID = 0x90000002 (SVGA_ID_2), read back; equal -> SVGA II. QEMU 7.2 accepts only ID_0/1/2
  (NOT ID_3 = 0x90000003). Version mismatch -> give up (fallback path).
- Mode: write WIDTH, HEIGHT, BITS_PER_PIXEL (must be 32 in QEMU, else it clears CONFIG_DONE), ENABLE=1; then read
  BYTES_PER_LINE and FB_OFFSET (QEMU: 0, stride = width*4, no padding) and FB_START (= BAR1 address).
  Limits: QEMU MAX 2368x1770; REG MAX_WIDTH/MAX_HEIGHT report the host limit; VRAM_SIZE bounds w*h*4.
  QEMU applies WIDTH/HEIGHT lazily (display refresh calls `vmsvga_check_size`), so re-read after a short wait.
- FIFO bring-up (Linux `vmw_fifo_init` convention, from memory -- verify): FIFO[MIN] = max(4096, MEM_REGS*4) bytes
  (MEM_REGS only with CAP_EXTENDED_FIFO), FIFO[MAX] = MEM_SIZE, FIFO[NEXT_CMD] = FIFO[STOP] = MIN; then CONFIG_DONE = 1.
  QEMU checks MIN/MAX/NEXT/STOP against its 64 KiB FIFO. QEMU runs the FIFO on a SYNC write (reg 21) (and, from memory,
  in its display refresh): write the command, advance NEXT_CMD, write SYNC = 1.
- Capabilities (reg 17): RECT_COPY 0x2, CURSOR 0x20, CURSOR_BYPASS 0x40, CURSOR_BYPASS_2 0x80, ALPHA_CURSOR 0x200,
  3D 0x4000, EXTENDED_FIFO 0x8000, MULTIMON 0x10000, PITCHLOCK 0x20000, IRQMASK 0x40000, DISPLAY_TOPOLOGY 0x80000,
  GMR 0x100000, TRACES 0x200000, GMR2 0x400000, SCREEN_OBJECT_2 0x800000.
  QEMU 7.2 reports: RECT_COPY | (CURSOR | CURSOR_BYPASS | CURSOR_BYPASS_2 if the display supports cursors).
  NO ALPHA_CURSOR, NO EXTENDED_FIFO in QEMU.

## 4. FIFO (u32 words, ring between MIN and MAX bytes)
- Header regs: 0 MIN, 1 MAX, 2 NEXT_CMD, 3 STOP; extended (needs CAP_EXTENDED_FIFO): 4 CAPABILITIES, 5 FLAGS, 6 FENCE,
  7 3D_HWVERSION, 8 PITCHLOCK, 9 CURSOR_ON, 10 CURSOR_X, 11 CURSOR_Y, 12 CURSOR_COUNT, 13 CURSOR_LAST_UPDATED,
  14 RESERVED, 15 CURSOR_SCREEN_ID, 16 DEAD.
- FIFO caps (word 4): FENCE 1<<0, ACCELFRONT 1<<1, PITCHLOCK 1<<2, VIDEO 1<<3, CURSOR_BYPASS_3 1<<4, ESCAPE 1<<5,
  RESERVE 1<<6, SCREEN_OBJECT 1<<7, GMR2 1<<8, SCREEN_OBJECT_2 1<<9, DEAD 1<<10.
- Commands: 1 UPDATE {x,y,w,h}; 3 RECT_COPY {sx,sy,dx,dy,w,h}; 19 DEFINE_CURSOR {id,hotX,hotY,w,h,andDepth,xorDepth,
  and-mask scanlines, xor scanlines}; 22 DEFINE_ALPHA_CURSOR {id,hotX,hotY,w,h, w*h ARGB u32}; 25 UPDATE_VERBOSE.
  Every command is a u32 command number followed by u32 arguments; write at NEXT_CMD, wrap at MAX -> MIN, publish by
  storing the new NEXT_CMD last (after a write barrier).
- QEMU 7.2 handles UPDATE, RECT_COPY, DEFINE_CURSOR (bpp 1 and 32). It CONSUMES BUT IGNORES DEFINE_ALPHA_CURSOR
  (prints "Unknown command"). UPDATE copies VRAM->display surface; since 7.x the surface IS the VRAM
  (`qemu_create_displaysurface_from`), so a screendump never shows stale pixels: QEMU cannot prove that the update
  rectangles are complete. The gate needs a kernel-side check for that (see 7).

## 5. Cursor
- Shape: ALPHA_CURSOR cap -> DEFINE_ALPHA_CURSOR (same BGRA tile as `vgpu.cursor_bild_fuellen`, built from
  `cursor.karte_bauen/cursor.deck`); else DEFINE_CURSOR with 32 bit xor image + 1 bit and-mask (QEMU path).
- Position/visibility: if CAP_EXTENDED_FIFO and FIFO caps has CURSOR_BYPASS_3 [VBOX?: expected on VirtualBox]:
  write FIFO[CURSOR_ON]=1, FIFO[CURSOR_X], FIFO[CURSOR_Y], then FIFO[CURSOR_COUNT]++ (host polls the counter).
  Else legacy registers: CURSOR_X, CURSOR_Y, then CURSOR_ON = 1 (SHOW) / 0 (HIDE) (QEMU path -> `dpy_mouse_set`).
  CURSOR_ON 2/3 = REMOVE_FROM_FB / RESTORE_TO_FB (bypass 2, not needed).
- QEMU screendumps do NOT contain the hardware cursor: "no software pointer in the picture" is testable by screendump,
  "pointer moves" only by the kernel counters (cursor defs / moves).

## 6. Resize
- Guest driven (works in QEMU and VirtualBox): new WIDTH/HEIGHT/BPP + ENABLE, read BYTES_PER_LINE, `fb.remap`.
  The VRAM address (BAR1) never changes, only the number of 2 MiB windows (`vmode.switch_to` does the same for VBE).
- Host driven (VirtualBox window resize / full screen / Windows scaling), FOUND 17.10.2026 (worker x4, from the VirtualBox source in
  reports/vmsvga-ref): the VMSVGA registers carry NO hint. `vbox-DevVGA-SVGA.cpp` does not offer SVGA_CAP_DISPLAY_TOPOLOGY (nor MULTIMON),
  and SVGA_REG_DISPLAY_WIDTH/HEIGHT just return the CURRENT mode (`pThis->svga.uWidth/uHeight`), DISPLAY_ID reads 0. The old poll
  (regs 39/40) could therefore never fire on VirtualBox. `Display::setVideoModeHint` (DisplayImpl.cpp) sends the hint (a) to the VGA device's
  VBVA/HGSMI mode-hint list (needs the HGSMI protocol, not implemented) and (b) to the guest device VMMDev
  (`pfnRequestDisplayChange`), always. The Qt window only sends a hint when the guest announced the graphics capability.
  => Implemented: `vmsvga.vmm_init` finds PCI 80ee:cafe, port BAR0, request page below 4 GiB; REPORT_GUEST_INFO(50), REPORT_GUEST_INFO2(58, name
  "OrientOS", version 7.2.20), REPORT_GUEST_STATUS(59) driver(20) + graphics(1100) Active(50), SET_GUEST_CAPABILITIES(56) graphics (bit 2).
  `vmm_hint` = VMMDevReq_GetDisplayChangeRequest2 (54, body xres,yres,bpp,eventAck,display; event_ack = 0 returns the most recent
  request without any handshake). Layouts: Linux `drivers/virt/vboxguest/vmmdev.h`, VirtualBox `include/VBox/VMMDev.h` (copies in
  data/vmmdev-ref). `host_pending` uses it when the device is up, else the topology registers (VMware/other).
- Too large hints (4K full screen, 150 % scaling: bigger than the card memory or the kernel's 16 MiB map window) are shrunk in
  `vmode.follow_host` by 1/16 steps with the same aspect ratio (host scales the view).
## 7. Integration map (where the code goes) -- found by reading the tree
- Detect+init: `kernel/ui/kgui.fi` `graphics()` right after `fb.init`/`fb.set_shadow` and the `vgpu.init` block:
  `if !novgpu && !vgpu.bereit && !novmsvga { vmsvga.init }`. Order: virtio-gpu > vmsvga > Bochs VBE > firmware LFB
  (`fb.init` "Weg 1" = multiboot/Limine LFB, "Weg 2" = Bochs VBE `vbe_set`). On VirtualBox the LFB usually comes from the
  loader (Weg 1); VMSVGA shares the VRAM (BAR1) with it, so ENABLE with the SAME size first, resize later.
- Word `novmsvga`: add a mode bit next to `kstate.M_NOVGPU` (see `kstate.fi` + the word parser in `kmain`).
- State page: own kdata page like `VGPU_OFF=0xF2000` (check `tools/kernel/memmap.py` for a free range).
- Frame boundary: `gfx.fi` `bild_fertig` -> add `vmsvga.present`. The copy into VRAM stays `fb.flush_rect` (VRAM is device
  memory, no zero-copy as with virtio-gpu); add an accumulator for the bounding box of the spans the diff path REALLY wrote
  (`first/last` per row in `flush_rect`), also in the non-diff branches, `flush`, `flush_stripe`, `flush_rows`, `present`.
  One UPDATE per frame with that box. Keep the shadow logic as is (`shadow_inval` on mode switch).
- Waage: `fb.tx_add` is already called per copied span; count UPDATE rectangles/pixels in new counters and print them in a
  `vmsvga:` line like `vgpu.say` (`okt= rect= bilder=`).
- Cursor hooks: `kernel/ui/wm.fi` ~14046..14103 call `vgpu.cursor_bereit/zeigen/bewegen/aus/an`; add the vmsvga twins
  behind the same functions.
- Mode switch: `vmode.fi` `switch_to` is Bochs-only (`vbe_set`, `S_LFB`); give it a backend switch to `vmsvga.set_mode`.
  Branch `staff/orientos-vmode-shadow` (shadow reallocated on bigger mode) must stay compatible.
- Build: `kernel/gfx/gfx.fi` + `gfx-off.fi` (`--gui off` stub) import the driver like `drv.gpu.vgpu.vgpu`.

## 8. Gate plan (`tools/vmsvga/run.sh`, patterns: tools/vgpuheads, tools/vgpuext, tools/vboxlag)
1. Detection line `vmsvga: bdf=.. id=0x90000002 caps=.. fifo=.. vram=..` in `-vga vmware` / `-device vmware-svga`.
2. Three or more modes (e.g. 800x600, 1024x768, 1280x720): screendump (first console) pixel-equal to
   a reference taken with `novmsvga`+Bochs at the same size.
3. Hardware cursor: no pointer pixels in the screendump near the mouse position; counters show defs once, moves per step.
4. Pointer move: octets per frame <= 64 KB (same urteil as tools/vboxlag), idle < 100 KB/s.
5. Update-rect completeness (QEMU cannot show it): kernel debug word compares back buffer and VRAM outside the sent
   rectangle at `present` and prints `vmsvga: verify bad=N` (expect 0).
6. Counter-proof: word `novmsvga` -> old path, the same measurement must FAIL (more octets / no UPDATE counters).
7. Regress, one at a time: tools/vgpuheads, tools/vgpuext, tools/vboxlag unchanged green.

## 9. Second pass 16.10. evening (worker vmsvga2) -- findings only, NO driver code yet
- QEMU 7.2 facts (vmware_vga.c): FIFO needs max >= min + 10 KiB, max <= 64 KiB, min >= 16; cursor defs/CAP_CURSOR* exist only if a display
  listener supports cursor define (VNC/GTK/SDL, NOT plain `-display none`) -> the gate must run with `-vnc`; BPP != 32 clears CONFIG_DONE;
  a SYNC write runs the FIFO at once; WIDTH/HEIGHT apply lazily in `vmsvga_check_size` (display refresh).
- QEMU's VNC server copies only the dirty rects into its server surface, while `screendump` reads VRAM directly: a tiny VNC client that applies
  ONLY received updates and is compared with `screendump` CAN prove UPDATE-rect completeness end to end (screendump alone cannot).
- LFB discovery: `fb.find_lfb()` takes BAR0 of the first class-03 device and skips I/O BARs, so VMSVGA (BAR0 = I/O) is never found by "Weg 2".
  `-vga vmware -kernel` has no Bochs VBE and no multiboot fb, so `fb.init` fails. Needs "Weg 3": VMSVGA sets the mode (WIDTH/HEIGHT/BPP/ENABLE) and
  hands `fb.init`/`fb.need_bytes` a synthetic multiboot info (flags bit 12, MB_FB_ADDR=88 u64, PITCH=96, WIDTH=100, HEIGHT=104, BPP=108,
  TYPE=109 (=1), RPOS/GPOS/BPOS=110/112/114) built in a kdata scratch page. Alternative for the gate: `-vga std -device vmware-svga` + `fb.remap` onto BAR1.
- Copy sites into the LFB (each calls `tx_add`; put the dirty-box accumulator exactly there): fb.fi `flush` (rows lo..hi), `flush_stripe`,
  `flush_rows` (non-stripe), `present` (rotation, 2 sites), `shadow_sync_all` (full), `flush_rect` (diff path: per row x+f4/4 .. +cnt/4 where
  `last > first`; stripe and non-diff branches: whole rect). The `dirty_rect` box (S_RX0..S_RVALID) is cleared ONLY by `rect_take` (vgpu), so
  vmsvga needs its own accumulator. Writers that bypass `tx_add` (no back buffer, /dev/fb users): keep a rate-limited full UPDATE as a safety net and count it.
- Free kdata gap for a state page: 0x170000..0x1C0000 (`python3 tools/kernel/memmap.py kernel -v`); free mode bits from 1101 (word 17, bit 13;
  MODE_WORDS = 18 -> up to 1151); word parser next to `hd_words` in kmain.fi (~6286); port I/O = `arch.dev_out32/dev_in32` (u16 port), VALUE port = BAR0+1;
  `apic.map_device(phys)` maps a 2 MiB uncached window -> cap the FIFO at 64 KiB.
- Hooks still virtio-only: gfx.fi `bild_fertig`/`gpu_ereignis`; kgui.fi `graphics()` after the `vgpu.init` block (~416) + `say`; wm.fi
  `hwcur_moeglich`/`hwcur_bewegen` (~14055..14103); vmode.fi `switch_to` (`ready()`, `vbe_set`, `S_LFB` are Bochs-only; `check_custom`/`karte_nimmt`
  probe Bochs registers) -> needs `backend_set`/`backend_lfb` and `ready()` true when VMSVGA is active.
- Verify idea (debug word): keep a "presented copy" of VRAM, at `present` compare everything OUTSIDE the sent box with it (count `bad`), then copy the box.

## 10. Third/fourth pass 16.10. night (worker vmsvga4): resize, gate, what is proven
- vmode backend switch: `vmode.probe` calls `probe_vmsvga` when `vmsvga.bereit` (candidate list >= 640x480 filtered by device limits, VRAM and the
  kernel map limit, no EDID, no Bochs registers touched); `backend_set` = `vmsvga.resize` or `vbe_set`; `switch_to` and its two fallbacks use it;
  `karte_nimmt` checks limits only. After the switch `vmsvga.resized` drops the dirty box, rebuilds the verify copy and sends one full UPDATE.
- Host-resize poll (`vmsvga.host_pending`, called from `gfx.gpu_ereignis` in the idle task, max every 250 ms): with CAP_DISPLAY_TOPOLOGY select
  DISPLAY_ID 0 and read DISPLAY_WIDTH/HEIGHT (regs 39/40). Acts only when the size differs from the mode, is >= 640x480 inside the device limits, was
  seen twice in a row and was not tried before; then `vmode.follow_host`. [VBOX?, UNVERIFIED: nobody has seen VirtualBox put a hint there.]
  QEMU 7.2 has no hint, so the poll is NOT exercised by the gate; the gate drives the same `follow_host` call from the test bed.
- Safety net: after 10 s without any UPDATE the next frame boundary sends one full UPDATE (writers that bypass `fb.vms_note`, e.g. /dev/fb).
- Cursor: QEMU takes DEFINE_CURSOR as xor image + and-mask; a VNC client receives a 32x32 RichCursor with 359 opaque / 665 transparent pixels
  (an arrow, not inverted). Alpha cursor (`DEFINE_ALPHA_CURSOR`) and CURSOR_BYPASS_3 FIFO position are code paths QEMU never takes: [VBOX?].
- Gate `tools/vmsvga/run.sh` (word `vmsvgahw` test bed in kgui.fi): see its header. Screendump of every mode is byte-identical to the Bochs-VBE run of
  the same kernel; a VNC client that applies ONLY the UPDATE rectangles ends up equal to the screendump (end-to-end proof that the rects are complete).

## 11. X4 (17.10.2026): host resize on VirtualBox
- Root cause of "VM window resize does nothing": see section 6 (no hint in the VMSVGA registers, VMMDev was never talked to).
- Test bed: QEMU has no VMMDev, so `vmsvga.vmm_fake` injects the hint and the real poll code (`host_pending`: two polls, sane size, differs
  from the mode) + `follow_host` run (gate `tools/vmsvga/run.sh`, lines `vmsvga: hint in=WxH p1= pend= rc= mode= dev= bad=`): 1137x683, 1280x721,
  4096x2304 (shrunk), 1920x1080, 1024x768. The VMMDev transport itself: laptop, `VBoxManage controlvm OrientOS setvideomodehint W H 32`.
- Serial line `vmmdev: io=0x.. up=1 ack=3 polls=N hint=WxH err=0 rc=0x0` (printed with the vmsvga report): ack bit 0 = capability accepted,
  bit 1 = graphics facility accepted.
