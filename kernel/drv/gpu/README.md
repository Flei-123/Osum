# kernel/drv/gpu
Native display and GPU drivers. `beam.fi` places copies around the raster of an Intel display (caller: `ui/wm/wmcompose.fi`),
`beamrule.fi` is its pure decision rule (gate `tools/vsync`, `beamsim.fi`). `intel/`, `ramback/` and `vgpu/` flip their own buffers.
