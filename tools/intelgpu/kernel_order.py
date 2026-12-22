#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Source-order checks for the kernel Intel GPU driver (no Intel GPU in QEMU, so these guards
cannot be exercised by a boot). Each rule runs on the real tree and on a mutated copy of the
function body; the mutated copy must fail (counter-proof). Prints OK/FAIL lines, exit 1 on FAIL."""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
DRV = ROOT / "kernel/drv/gpu/intel"
KGSTAGE = ROOT / "kernel/ui/kgui/kgstage.fi"
WMCOMPOSE = ROOT / "kernel/ui/wm/wmcompose.fi"
FBDRAW = ROOT / "kernel/gfx/fb/fbdraw.fi"
GFX = ROOT / "kernel/gfx/gfx.fi"
TRAP = ROOT / "kernel/arch/x86_64/trap.fi"
SCHLAF = ROOT / "kernel/sched/schlaf.fi"
PTE_WRITERS = ("ggtt.map_linear(", "ggtt.map_linear_attr(", "dbuf.setup(")
INVALIDATE = "ggtt.invalidate("


def functions(text):
    parts = re.split(r"^(?=fn )", text, flags=re.M)
    return {re.match(r"fn (\w+)", p).group(1): p for p in parts if p.startswith("fn ")}


def body(file, name):
    path = file if isinstance(file, pathlib.Path) else DRV / file
    return functions(path.read_text(encoding="latin-1"))[name]


def flushed_after_pte_writes(src):
    last_write = max(src.rfind(w) for w in PTE_WRITERS)
    return last_write < 0 or src.find(INVALIDATE, last_write) > last_write


def before(src, first, second):
    a, b = src.find(first), src.find(second)
    return a >= 0 and b >= 0 and a < b


def stripe_guarded(src):
    return before(src, "fb.stripe(ks)", "copy_front(ks")


def ddb_checked(src):
    return before(src, "ddb_ready(ks)", "mmframe.frame_run(") and before(src, "ggtt.invalidate(", "mmio.permit_cursor()")


def plane_shrinks_first(src):
    return before(src, "put_plane_range(curddb.new_plane_raw())", "put_cursor_range(curddb.cursor_raw()")


def ddb_window_closed(src):
    return before(src, "mmio.permit_ddb()", "put_plane_range(") and before(src, "put_cursor_range(old_cur", "mmio.forbid_ddb()")


def cursor_restored_first(src):
    return before(src, "put_cursor_range(old_cur", "put_plane_range(old_plane)")


def back_forces_present(src):
    # r1350: attach succeeded but the WM never called fb.flip (vsync path off) -> back_presented stayed 0 on the HP
    return before(src, "igback.attach(state)", "wmpresent.set_vsync(state, true)") \
        and before(src, "wmpresent.set_vsync(state, true)", "wmpresent.pend_add(state, 0, 0, w, h)") \
        and "ramback.attach(state)" in src and "M_NOPRESENT)\n        && (igback.attach(" in src


def compose_presents_frame(src):
    # compose = compose_frame + present_frame; the present half must stay in every caller of compose
    return before(src, "compose_frame(state)", "present_frame(state, painted)")


def present_shows_pending(src):
    # r1350: vsync mode only queues damage (S_PEND); every wmcompose.compose caller (sign-in screen, shell loop) must
    # reach fb.flip through present_pending, not just the WMHOLD demo loop in kgstage
    return before(src, "S_VSYNC", "present_pending(state)")


def word_only(src):
    # the render trial must never become a default: its only switch is the boot word
    return "M_INTELGPURCS" in src and "default" not in src


def drop_lines(src, needle):
    return "\n".join(l for l in src.splitlines() if needle not in l)


RULES = [
    ("igflip.stage flushes the GGTT after dbuf.setup", "igflip.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igcursor.stage flushes the GGTT after the cursor PTEs", "igcursor.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igblit.stage flushes the GGTT after the pool PTEs", "igblit.fi", "stage", flushed_after_pte_writes, INVALIDATE),
    ("igprobe.remap flushes the GGTT after the remap", "igprobe.fi", "remap", flushed_after_pte_writes, INVALIDATE),
    ("igflip.stage refuses a striped front before copy_front", "igflip.fi", "stage", stripe_guarded, "fb.stripe(ks)"),
    ("kgstage.surface turns the vsync present path on after igback.attach", KGSTAGE, "surface", back_forces_present,
     "wmpresent.set_vsync(state, true)"),
    ("wmcompose.compose presents the composed frame", WMCOMPOSE, "compose", compose_presents_frame,
     "present_frame(state, painted)"),
    ("wmcompose.present_frame shows the queued vsync damage (fb.flip) for every caller", WMCOMPOSE, "present_frame",
     present_shows_pending, "present_pending(state)"),
    ("igcursor.stage checks the cursor DDB before enabling", "igcursor.fi", "stage", ddb_checked, "ddb_ready(ks)"),
    ("igcurddb.program shrinks plane 1 before it writes the cursor range", "igcurddb.fi", "program", plane_shrinks_first,
     "put_plane_range(curddb.new_plane_raw())"),
    ("igcurddb.program closes the DDB write window after the last write", "igcurddb.fi", "program", ddb_window_closed,
     "mmio.forbid_ddb()"),
    ("igcurddb.program puts the cursor range back before plane 1", "igcurddb.fi", "program", cursor_restored_first,
     "put_cursor_range(old_cur"),
    ("igrcs.bring_up flushes the GGTT after the render pool PTEs", "igrcs.fi", "bring_up", flushed_after_pte_writes, INVALIDATE),
    ("igrcs.bring_up records the crumb before it allocates or touches the hardware", "igrcs.fi", "bring_up",
     lambda s: before(s, "igcrumb.step(ks, steps.S_RCS)", "mmframe.frame_run("), "igcrumb.step(ks, steps.S_RCS)"),
    ("igrcs.bring_up opens the render registers only after the pool is mapped", "igrcs.fi", "bring_up",
     lambda s: before(s, "ggtt.invalidate(", "mmio.permit_render()"), "mmio.permit_render()"),
    ("igrcs.bring_up programs MOCS after permit_render and before engine.setup", "igrcs.fi", "bring_up",
     lambda s: before(s, "mmio.permit_render()", "mocs12.program(") and before(s, "mocs12.program(", "engine.setup("), "mocs12.program("),
    ("igrcs.bring_up attaches the page tables after the engine setup", "igrcs.fi", "bring_up",
     lambda s: before(s, "engine.setup(", "igppgtt.attach_context("), "igppgtt.attach_context("),
    ("igrcs.stage refuses a part without Gen12 engines before it bring_up", "igrcs.fi", "stage",
     lambda s: before(s, "ids.uses_gen12_engines(", "bring_up(ks)"), "ids.uses_gen12_engines("),
    ("igrcs.stage needs the copy engine stage (page tables) before it bring_up", "igrcs.fi", "stage",
     lambda s: before(s, "igblit.ready()", "bring_up(ks)"), "igblit.ready()"),
    ("igrcs.stage hangs deliberately only after the batch stored the magic", "igrcs.fi", "stage",
     lambda s: before(s, "fail(S_VERIFY)", "hang_trial()"), "fail(S_VERIFY)"),
    ("igrcs.stage runs the E4c PIPE_CONTROL proof batch before the deliberate hang", "igrcs.fi", "stage",
     lambda s: before(s, "run_pipe_batch()", "hang_trial()"), "run_pipe_batch()"),
    ("igrcs.stage runs E4d 3D rect only after hang recovery succeeded", "igrcs.fi", "stage",
     lambda s: before(s, "g_hang_test == H_RECOVERED", "run_3d_trial(ks)"), "run_3d_trial(ks)"),
    ("igrcs.stage replays the experiment variants only after hang recovery succeeded", "igrcs.fi", "stage",
     lambda s: before(s, "g_hang_test == H_RECOVERED", "d3_variants(ks)"), "d3_variants(ks)"),
    ("igrcs.run_3d_variant validates the 3D batch with rcsparse12 before submitting", "igrcs.fi", "run_3d_variant",
     lambda s: before(s, "rcsparse12.walk(", "run_ring("), "rcsparse12.walk("),
    ("igrcs.run_3d_variant syncs PPGTT pool and flushes arena caches before submitting", "igrcs.fi", "run_3d_variant",
     lambda s: before(s, "igppgtt.sync_pool()", "run_ring(") and before(s, "igflush.settle(cpu, rcs3d12.ARENA_BYTES", "run_ring("),
     "igflush.settle(cpu, rcs3d12.ARENA_BYTES"),
    ("igrcs.run_3d_variant invalidates RT caches before CPU pixel readback", "igrcs.fi", "run_3d_variant",
     lambda s: before(s, "igflush.settle(cpu + rcs3d12.RT_OFF", "rcs3d12.pixel_at("),
     "igflush.settle(cpu + rcs3d12.RT_OFF"),
    ("igrcs.hang_trial puts the spinner page back after the hang", "igrcs.fi", "hang_trial",
     lambda s: before(s, "igspin.arm()", "igspin.disarm()"), "igspin.disarm()"),
    ("igflip.stage permits the render pool PTEs together with the other pools", "igflip.fi", "stage",
     lambda s: before(s, "g_rcs_pages = rcspool12.POOL_PAGES", "mmio.permit_ggtt("), "g_rcs_pages = rcspool12.POOL_PAGES"),
    ("probe.rcs_wanted is the word and nothing else (never a default)", "probe.fi", "rcs_wanted", word_only, "M_INTELGPURCS"),
    ("probe.blit_wanted starts the engine stage for the render word", "probe.fi", "blit_wanted",
     lambda s: "rcs_wanted(ks)" in s, "rcs_wanted(ks)"),
    ("igback.leave releases PSR before the framebuffer is written directly", "igback.fi", "leave",
     lambda s: before(s, "igpsr.release(", "igflip.copy_words("), "igpsr.release("),
    ("igback.present engages PSR only after a committed present", "igback.fi", "present",
     lambda s: before(s, "igflip.commit()", "igpsr.engage(") and "c == backbuf.C_PRESENTED && igflip.bb_presented() == igpsr.ENGAGE_AFTER_PRESENTS" in s,
     "igpsr.engage("),
    ("igback.present drops PSR when a flip had to be rolled back", "igback.fi", "present",
     lambda s: "c == backbuf.C_RETRY && igpsr.engaged()" in s and before(s, "igpsr.engaged()", "igpsr.release(false)"), "igpsr.release(false)"),
    ("igback.hook releases PSR when the front buffer is about to be written directly", "igback.fi", "hook",
     lambda s: before(s, "fb.EXT_FRONT_WRITE", "igpsr.release(") and before(s, "igpsr.release(", "return present(state)"),
     "igpsr.release("),
    ("igback.attach refuses once the display fell back (also after a takeover)", "igback.fi", "attach",
     lambda s: before(s, "igfallback.active()", "fb.ext_attach("), "igfallback.active()"),
    ("igtakeover.stand_down refuses while an engine runs, before it touches the display", "igtakeover.fi", "stand_down",
     lambda s: before(s, "igblit.ready() || igrcs.ready()", "igcursor.shutdown_on_fallback("), "igblit.ready() || igrcs.ready()"),
    ("igtakeover.stand_down points the plane back at the front after the picture was copied there", "igtakeover.fi", "stand_down",
     lambda s: before(s, "igfallback.trigger_with_state(", "igflip.restore()"), "igflip.restore()"),
    ("fbdraw.write_bytes (/dev/fb) tells the driver before it writes the front buffer", FBDRAW, "write_bytes",
     lambda s: before(s, "front_write_notice(state)", "copy_words(dst"), "front_write_notice(state)"),
    ("gfx.panikbild tells the driver before the panic picture is drawn", GFX, "panikbild",
     lambda s: before(s, "fb.front_write_notice(state)", "kguihook.panikbild("), "fb.front_write_notice(state)"),
    ("schlaf.fb_pattern_write tells the driver before it writes the front buffer", SCHLAF, "fb_pattern_write",
     lambda s: before(s, "gfx.fb_front_write_notice(state)", "__mmio_write64("), "gfx.fb_front_write_notice(state)"),
    ("igdmc.load_from drops the power well requests only after DC5/DC6 are allowed", "igdmc.fi", "load_from",
     lambda s: before(s, "dmc.allow_dc(", "mmio.permit_pw()") and before(s, "mmio.permit_pw()", "pwwell.release_unused("),
     "mmio.permit_pw()"),
    ("igpsr.engage arms the write guard before it touches the registers", "igpsr.fi", "engage",
     lambda s: before(s, "mmio.permit_psr()", "psrenable.engage("), "mmio.permit_psr()"),
    ("igvbl.stage needs a ticking pipe counter before it programs the MSI", "igvbl.fi", "stage",
     lambda s: before(s, "igvblank.status() != igvblank.S_OK", "msi.arm("), "igvblank.status()"),
    ("igvbl.stage opens the register allow-list only after the MSI is armed", "igvbl.fi", "stage",
     lambda s: before(s, "msi.arm(", "mmio.permit_vbl()") and before(s, "mmio.permit_vbl()", "g_ready = true"), "mmio.permit_vbl()"),
    ("igvbl.begin retargets the MSI before any interrupt source is enabled", "igvbl.fi", "begin",
     lambda s: before(s, "follow_cpu()", "vblirq.arm("), "follow_cpu()"),
    ("igvbl.begin opens the window flag before the sources are enabled", "igvbl.fi", "begin",
     lambda s: before(s, "g_armed = true", "vblirq.arm("), "g_armed = true"),
    ("igvbl.begin snapshots the interrupt sequence before the sources are enabled", "igvbl.fi", "begin",
     lambda s: before(s, "g_window_seq = seq_now()", "vblirq.arm("), "g_window_seq = seq_now()"),
    ("igvbl.pause waits against the snapshot taken at begin", "igvbl.fi", "pause",
     lambda s: "wait_for_irq(g_window_seq)" in s, "wait_for_irq(g_window_seq)"),
    ("igvbl.end closes the window flag before it touches the registers", "igvbl.fi", "end",
     lambda s: before(s, "g_armed = false", "vblirq.disarm("), "g_armed = false"),
    ("igvbl.irq touches no register outside an armed window", "igvbl.fi", "irq",
     lambda s: before(s, "if !g_armed {", "vblirq.service("), "if !g_armed {"),
    ("igvbl.irq disarms the sources on a storm", "igvbl.fi", "irq",
     lambda s: before(s, "vblwatch.W_STORM", "vblirq.disarm("), "vblirq.disarm("),
    ("igvbl.pause spins like before when the window is not armed", "igvbl.fi", "pause",
     lambda s: before(s, "!g_armed", "return mmio.us(n)") and before(s, "return mmio.us(n)", "wait_for_irq("), "return mmio.us(n)"),
    ("igvbl.sleep_once halts only through the lost-wake-up-safe sti;hlt pair", "igvbl.fi", "sleep_once",
     lambda s: before(s, "interrupts_on()", 'asm("cli")') and before(s, 'asm("cli")', 'asm("sti\\nhlt")'), 'asm("cli")'),
    ("igflip.present brackets the flip with the interrupt window", "igflip.fi", "present",
     lambda s: before(s, "igvbl.begin()", "dbuf.present(") and before(s, "dbuf.present(", "igvbl.end()") and "igvbl.pause" in s, "igvbl.begin()"),
    ("igflip.commit brackets the flip with the interrupt window", "igflip.fi", "commit",
     lambda s: before(s, "igvbl.begin()", "backbuf.commit(") and before(s, "backbuf.commit(", "igvbl.end()") and "igvbl.pause" in s, "igvbl.end()"),
    ("igflip.restore brackets the flip with the interrupt window", "igflip.fi", "restore",
     lambda s: before(s, "igvbl.begin()", "dbuf.restore_front(") and before(s, "dbuf.restore_front(", "igvbl.end()") and "igvbl.pause" in s, "igvbl.begin()"),
    ("trap.entry hands the GPU vector to igvbl before the shared device vectors", TRAP, "entry",
     lambda s: "vector == igvbl.VECTOR" in s and before(s[s.find("vector == igvbl.VECTOR"):], "igvbl.irq(state)", "eoi(state, vector)")
     and before(s[s.find("vector == igvbl.VECTOR"):], "eoi(state, vector)", "irqshare.device_vector(vector)"),
     "igvbl.irq(state)"),
    ("mmio.wr opens the vblank allow-list only after permit_vbl", "mmio.fi", "wr",
     lambda s: "g_allow_vbl && vblirq.write_ok" in s, "g_allow_vbl"),
    ("mmio.engine_write_allowed opens the render allow-list only after permit_render", "mmio.fi", "engine_write_allowed",
     lambda s: "g_allow_render && rcspool12.engine_write_ok" in s, "g_allow_render"),
    ("mmio.engine_write_allowed opens MOCS writes only after permit_render", "mmio.fi", "engine_write_allowed",
     lambda s: "g_allow_render && mocs12.write_ok" in s, "mocs12.write_ok"),
]


def main():
    fails = 0
    for name, file, fn, rule, needle in RULES:
        src = body(file, fn)
        for label, ok in ((name, rule(src)), ("counter-proof: " + name, not rule(drop_lines(src, needle)))):
            print(("OK   " if ok else "FAIL ") + label)
            fails += 0 if ok else 1
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
