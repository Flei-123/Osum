# kernel/gfx/vmode

Video mode selection. `kernel/gfx/vmode.fi` keeps the export block and one-line wrappers; bodies live here.

- `vmodebase`: shared constants and statics.
- `vmodecand`: candidate modes, PCI config access, acceptance checks.
- `vmodeedid`: EDID read/parse, DPI scale, DTD scan.
- `vmodeboot`: boot-time fit, auto scale, custom resolution checks.
- `vmodelut`: brightness/contrast/gamma/night tables.
- `vmodeprobe`: backend probing, LUT build, self test.
- `vmodecfg`: mode/parse/want helpers and custom self test.

Gates: `customres`, `display`, `fracscale`.
