# /proc/gpu field reference

Single definition of every `/proc/gpu` field. Producer: `kernel/fs/procfs/pfgpu.fi` (compositor and engine lines) and
`kernel/fs/procfs/pfsys.fi` (adapter lines). Consumer: `kernel/user/tmgpu.fi` (parse), `kernel/user/tmgpuwin.fi` (windows),
`kernel/user/tmgpumodel.fi` (pure math), `kernel/user/taskmgr/{tkgpu,tkstats}.fi` (paint). `-1` means "not measurable" and is shown as "–", never as 0 or 100 %.

| Field | Unit | Kind |
|---|---|---|
| `gpu0.util_pm` | per mille over the window since the previous read | gauge; `util_src` 3 = ring busy time, 4 = RC6 (non-RC6 share) |
| `gpu0.eng_n` | samples taken so far | cumulative counter (NOT a percentage, NOT a window size) |
| `gpu0.eng_render/copy/video/enhance` | samples in which that engine's MI_MODE showed "busy" | cumulative counter, always <= `eng_n` |
| `gpu0.comp_n` / `comp_us` / `comp_us_max` / `comp_slow` | frames / microseconds composing / slowest frame / frames over 16 ms | cumulative |
| `gpu0.vram_used_bytes` / `vram_total_bytes` | bytes | gauge; on a shared-memory GPU (`mem_kind 2`) used == total by definition, so the task manager shows one value |
| `gpu0.driver_heap_bytes` | kernel memory the Linux driver module holds (kmalloc + page runs); only with such a driver | gauge; rises and falls with clients, must not climb over many open/close cycles |
| `gpu0.frames` | flips counted by the display backend | cumulative, 0 where the flip path does not count |

Engine share (per mille) = delta(`eng_X`) * 1000 / delta(`eng_n`) between two reads (`tmgpumodel.engine_busy_pm`).
A sample counts as busy only while the GT core status reads RC0 (`engidle.engine_busy`): a power-gated engine reads
MI_MODE 0, which is indistinguishable from "idle bit clear" and made every engine 100 % on Tiger Lake.
Gate: `tools/intelgpu` (oracle `engidle`, mutant `eng_rc6_gate`), `tools/tmgpu` (consumer math).
