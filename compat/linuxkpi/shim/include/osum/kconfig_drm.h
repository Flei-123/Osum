/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef OSUM_KCONFIG_DRM_H
#define OSUM_KCONFIG_DRM_H
#include <linux/kconfig.h>
/* kbuild force-includes compiler_types.h; some DRM headers (drm_atomic_uapi.h) use __must_check before any include. */
#include <linux/compiler_types.h>
/* Default x86-64 desktop configuration of the DRM ladders (drmcore, i915, amdgpu), not a product configuration. */
#define CONFIG_X86 1
#define CONFIG_X86_64 1
#define CONFIG_64BIT 1
#define CONFIG_MMU 1
#define CONFIG_PCI 1
#define CONFIG_PM 1
#define CONFIG_ACPI 1
#define CONFIG_HZ 250
#define CONFIG_DRM 1
#define CONFIG_DRM_PRIVACY_SCREEN 1
#define CONFIG_DRM_PANEL 1
#define CONFIG_DRM_PANEL_BRIDGE 1
#define CONFIG_OF 1
#define CONFIG_DRM_KMS_HELPER 1
#define CONFIG_DRM_DISPLAY_HELPER 1
#define CONFIG_DRM_DISPLAY_DP_HELPER 1
#define CONFIG_DRM_DISPLAY_HDMI_HELPER 1
#define CONFIG_DRM_DISPLAY_HDCP_HELPER 1
#define CONFIG_DRM_DISPLAY_DP_TUNNEL 1
#define CONFIG_DRM_DISPLAY_DP_AUX_CHARDEV 1
#define CONFIG_DRM_DISPLAY_DP_AUX_CEC 1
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
#define CONFIG_DRM_I915_GVT 1
#define CONFIG_DRM_AMD_DC_FP 1
#define CONFIG_DRM_AMD_DC_HDCP 1
#define CONFIG_BACKLIGHT_CLASS_DEVICE 1
#define CONFIG_DRM_FBDEV_EMULATION 1
#define CONFIG_DEBUG_FS 1
#endif
