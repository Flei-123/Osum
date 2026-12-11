/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ACPI_VIDEO_H
#define LKPI_ACPI_VIDEO_H
#include <linux/types.h>
#include <linux/notifier.h>
/* ACPI backlight/output control: absent unless the firmware exposes it; the helpers report "not supported". */
static inline int acpi_video_register(void) { return -ENODEV; }
static inline void acpi_video_unregister(void) { }
static inline bool acpi_video_backlight_use_native(void) { return true; }
#endif
