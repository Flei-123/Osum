# tools/gpudesk

Hand-started probe for the GPU desktop compositor (docs/GPU-PLAN.md section 17). Not part of any image or gate.

- `scanout_probe.fi`: entry point. Imports the lit scan-out buffer into Vulkan, copies a buffer into it, times the
  copies and compares the screen before and after. It writes back what it read, so the picture does not change.
- `drm_scanout.fi`: the scan-out as a dma-buf through standard DRM ioctls, without keeping DRM master (a master would
  stop the kernel from moving the cursor plane).
- `gpu_copy.fi`: one timed `vkCmdCopyBuffer` of a damage rectangle.
- `build.sh`: musl-linked dynamic binary (the form that can load `libvulkan.so.1`).

Needs Firn with `gpu.vk_dmabuf` (branch `staff/firn-vk-dmabuf`, not yet in the pinned toolchain):

    FIRNC=~/.firn/versions/0.1.6070/bin/firnc FIRNLIB=<firn worktree>/lib tools/gpudesk/build.sh \
        tools/gpudesk/scanout_probe.fi /tmp/scanout_probe

Run it on a machine whose display belongs to a Linux DRM driver (`/proc/gpu` owner=i915) with the `mesa` package.
