/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_BACKLIGHT_H
#define LKPI_LINUX_BACKLIGHT_H
#include <linux/device.h>
struct backlight_device;
struct backlight_ops { int options; int (*update_status)(struct backlight_device *); int (*get_brightness)(struct backlight_device *); };
struct backlight_properties { int brightness; int max_brightness; int power; int fb_blank; int type; unsigned int state; int scale; };
#define BL_CORE_SUSPENDRESUME (1 << 0)
#define BACKLIGHT_POWER_ON (0)
#define BACKLIGHT_POWER_OFF (4)
#define BACKLIGHT_POWER_REDUCED (1)
#define BACKLIGHT_RAW 1
struct backlight_device { struct backlight_properties props; const struct backlight_ops *ops; struct device dev; };
struct backlight_device *backlight_device_register(const char *name, struct device *parent, void *devdata, const struct backlight_ops *ops, const struct backlight_properties *props);
void backlight_device_unregister(struct backlight_device *bd);
int backlight_update_status(struct backlight_device *bd);
static inline void *bl_get_data(struct backlight_device *bd) { (void)bd; return NULL; }
#endif
