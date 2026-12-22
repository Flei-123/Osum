/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef OSUM_KCONFIG_DRM_H
#define OSUM_KCONFIG_DRM_H
#include <linux/kconfig.h>
/* kbuild force-includes compiler_types.h; some DRM headers (drm_atomic_uapi.h) use __must_check before any include. */
#include <linux/compiler_types.h>
/* Units that export symbols reach export.h through header chains the shim does not have. */
#include <linux/export.h>
/* Default x86-64 desktop configuration of the DRM ladders (drmcore, i915, amdgpu), not a product configuration. */
#define CONFIG_X86 1
#define CONFIG_X86_64 1
#define CONFIG_64BIT 1
#define CONFIG_MMU 1
#define CONFIG_PCI 1
#define CONFIG_PM 1
#define CONFIG_PRINTK 1
#define CONFIG_ACPI 1
#define CONFIG_HZ 250
#define CONFIG_DRM 1
#define CONFIG_DRM_PRIVACY_SCREEN 1
#define CONFIG_DRM_PANEL 1
#define CONFIG_DRM_KMS_HELPER 1
#define CONFIG_DRM_DISPLAY_HELPER 1
#define CONFIG_DRM_DISPLAY_DP_HELPER 1
#define CONFIG_DRM_DISPLAY_HDMI_HELPER 1
#define CONFIG_DRM_DISPLAY_HDCP_HELPER 1
#define CONFIG_DRM_DISPLAY_DP_TUNNEL 1
#define CONFIG_DRM_DISPLAY_DP_AUX_CHARDEV 1
#define CONFIG_DRM_LOAD_EDID_FIRMWARE 1
#define CONFIG_DRM_BUDDY 1
#define CONFIG_DRM_TTM 1
#define CONFIG_DRM_SCHED 1
#define CONFIG_DRM_GPUVM 1
#define CONFIG_DRM_I915 1
#define CONFIG_DRM_AMDGPU 1
#define CONFIG_DRM_AMD_DC 1
/* Every chip generation of the driver is built, not just the test machines (GPU plan section 5). */
#define CONFIG_DRM_AMDGPU_SI 1
#define CONFIG_DRM_AMDGPU_CIK 1
#define CONFIG_DRM_AMDGPU_USERPTR 1
#define CONFIG_DRM_AMD_DC_SI 1
#define CONFIG_DRM_AMD_ACP 1
#define CONFIG_HSA_AMD 1
#define CONFIG_DRM_I915_CAPTURE_ERROR 1
#define CONFIG_DRM_I915_COMPRESS_ERROR 1
#define CONFIG_DRM_I915_USERPTR 1
#define CONFIG_DRM_I915_PXP 1
#define CONFIG_DRM_I915_REQUEST_TIMEOUT 20000
#define CONFIG_DRM_I915_FENCE_TIMEOUT 10000
#define CONFIG_DRM_I915_USERFAULT_AUTOSUSPEND 250
#define CONFIG_DRM_I915_HEARTBEAT_INTERVAL 2500
#define CONFIG_DRM_I915_PREEMPT_TIMEOUT 640
#define CONFIG_DRM_I915_PREEMPT_TIMEOUT_COMPUTE 7500
#define CONFIG_DRM_I915_MAX_REQUEST_BUSYWAIT 8000
#define CONFIG_DRM_I915_STOP_TIMEOUT 100
#define CONFIG_DRM_I915_TIMESLICE_DURATION 1
#define CONFIG_DRM_AMD_DC_FP 1
#define CONFIG_DRM_AMD_DC_HDCP 1
#define CONFIG_DRM_I915_DP_TUNNEL 1
#define CONFIG_DRM_I915_FORCE_PROBE ""
#define CONFIG_MMU_NOTIFIER 1
#define CONFIG_DRM_AMD_ISP 1
#define CONFIG_HMM_MIRROR 1
#define CONFIG_HSA_AMD_SVM 1
#define CONFIG_DEVICE_PRIVATE 1
#define CONFIG_ZONE_DEVICE 1
/* Subsystems the Osum kernel does not have. They stay UNSET, so the real headers supply their CONFIG=n inlines and the
 * driver code that needs them compiles out, exactly as in a Linux build without them (docs/GPU-PLAN.md 16; the set only
 * shrinks, tools/lkpidrm/run.sh checks it). Add nothing here to hide a missing function: that is what the shim is for.
 *   CONFIG_DEBUG_FS               no debugfs (the debugfs units are already excluded, units/exceptions.txt)
 *   CONFIG_DRM_FBDEV_EMULATION    no fbdev console; user space drives KMS directly (Mesa, Wayland)
 *   CONFIG_DRM_I915_GVT           GVT-g mediated passthrough needs a hypervisor (kvm, vfio, mdev), not a graphics function
 *   CONFIG_PERF_EVENTS            no perf subsystem (i915 PMU is a profiling counter export)
 *   CONFIG_BACKLIGHT_CLASS_DEVICE no sysfs backlight class; the panel brightness registers are still programmed by i915
 *   CONFIG_OF                     x86 platform, no device tree
 *   CONFIG_DRM_DISPLAY_DP_AUX_CEC no CEC core (HDMI-CEC over DP AUX is a convenience, not a display function)
 *   CONFIG_DRM_PANEL_BRIDGE       panel bridges are device-tree/SoC glue; PC panels are driven by i915 itself
 *   CONFIG_HWMON                  no hwmon sysfs class; power/temperature stay readable through the driver
 *   CONFIG_COMPAT                 64-bit user space only, no 32-bit ioctl layer
 */
#endif
