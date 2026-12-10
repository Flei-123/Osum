# gpu/vgpu

virtio-gpu 2D/3D driver: virgl capset/context/clear/draw, window-manager 3D compositing and their probes.

- Files: vgpu.fi (exported wrappers), vgpucmd/vgpucursor/vgpulife/vgpubase.fi (command queue, cursor + backing, bring-up/resize/shutdown, shared consts; moved out of vgpu.fi to stay under the giant limit), vgpu3d*.fi (3D), vgpu3dwm*.fi (compositor path)
- Gates: vgpuheads, vgpuhw, vgpuext, vgpu3d, vgpu3dcomp, gpucomp, gpucompdesk, wmheads (manifest: tools/qa/gates.tsv)
- Parent layout: kernel/README.md
