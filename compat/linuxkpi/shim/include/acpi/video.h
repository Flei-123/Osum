/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ACPI_VIDEO_H
#define LKPI_ACPI_VIDEO_H
#include <linux/types.h>
#include <linux/notifier.h>
/* ACPI backlight/output control: absent unless the firmware exposes it; the helpers report "not supported". */
enum acpi_backlight_type {
	acpi_backlight_undef = -1,
	acpi_backlight_none = 0,
	acpi_backlight_video,
	acpi_backlight_vendor,
	acpi_backlight_native,
	acpi_backlight_nvidia_wmi_ec,
	acpi_backlight_apple_gmux,
};
static inline enum acpi_backlight_type acpi_video_get_backlight_type(void) { return acpi_backlight_native; }
static inline int acpi_video_register(void) { return -ENODEV; }
static inline void acpi_video_unregister(void) { }
static inline void acpi_video_register_backlight(void) { }
static inline bool acpi_video_backlight_use_native(void) { return true; }
#ifndef ACPI_VIDEO_CLASS
#define ACPI_VIDEO_CLASS "video"
#endif
#ifndef ACPI_VIDEO_NOTIFY_PROBE
#define ACPI_VIDEO_NOTIFY_PROBE 0x81
#endif
#endif
