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
#define CONFIG_DRM_KMS_HELPER 1
#define CONFIG_DRM_DISPLAY_HELPER 1
#define CONFIG_DRM_DISPLAY_DP_HELPER 1
#define CONFIG_DRM_DISPLAY_HDMI_HELPER 1
#define CONFIG_DRM_DISPLAY_HDCP_HELPER 1
#define CONFIG_DRM_BUDDY 1
#define CONFIG_DRM_TTM 1
#define CONFIG_DRM_SCHED 1
#define CONFIG_DRM_GPUVM 1
#define CONFIG_DRM_I915 1
#define CONFIG_DRM_AMDGPU 1
#define CONFIG_DRM_AMD_DC 1
#define CONFIG_DRM_AMD_DC_FP 1
#define CONFIG_DRM_AMD_DC_HDCP 1
#define CONFIG_BACKLIGHT_CLASS_DEVICE 1
#define CONFIG_DRM_FBDEV_EMULATION 1
#define CONFIG_DEBUG_FS 1
#endif
