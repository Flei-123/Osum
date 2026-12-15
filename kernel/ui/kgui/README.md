# kernel/ui/kgui

Boot-time GUI stages and kernel-side desktop services, split out of the old `kgui.fi` (pure moves). `kgui.fi`
(one level up) re-exports the hook entry points; `kguiwire.fi` binds them to `gfx/kguihook` at early init.

| file | lines | holds |
|---|---|---|
| `kgstage.fi` | 1774 | `stage_graphics` / `stage_surface` / `stage_hold`, `say_*` diagnostics, `tile_*` stage of the tile tree, `panikbild` (panic picture), USB report, memory-pressure GUI |
| `kgrun.fi` | 1894 | boot board and header lines, crash lines, stall detector (`stall_tick`), `grace_*` start checks, font and glyph loading, plug-in registry stage |
| `kgsvc.fi` | 1874 | boot-word `parse`, service spawners (`desk_spawn*`, `sv2_*`, shell/jarvis/netd), watchdogs (window, lock, zombie, shell respawn, standby, sign-out), locale and keyboard-layout setup, `k15_start`, heartbeat text |
| `kgdisp.fi` | 1562 | display bring-up and mode stage, framebuffer rate benchmarks, virtio-gpu / vmsvga bring-up scripts, test pictures |
| `kgwm.fi` | 1084 | graphics start, window-manager rounds and benchmarks, heartbeat (`beat_*`), taskbar state |
| `kgptr.fi` | 100 | pointer rescue: while no desktop round completes for 50 ms, the timer bottom half (`stall_tick`) polls module input drivers (intelthc touchpad) and moves the hardware cursor plane; gate `uihang` run D |
| `kgfontconf.fi` | 108 | font configuration reader (`sans_path`, `mono_path`, `bold_path`) |
| `kgbase.fi` | 28 | shared constants |

Three kinds of code live here and leave the kernel on different schedules: boot and panic pictures (a
minimal kernel console stays), benchmarks and demos behind boot words (move to ring-3 tools or are deleted with
their gates), and watchdogs and spawners (move to the service manager `svcosum`).

Callers: `gfx/kguihook` hooks, `kernel/init`. Gates: `desktop`, `k15`, `boot`, `latency`, `fbperf`, `stall`, `uihang`,
`vmsvga*`, `vgpu*`.
