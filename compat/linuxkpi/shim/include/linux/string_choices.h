/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_STRING_CHOICES_H
#define LKPI_LINUX_STRING_CHOICES_H
#include <linux/types.h>
static inline const char *str_yes_no(bool v) { return v ? "yes" : "no"; }
static inline const char *str_on_off(bool v) { return v ? "on" : "off"; }
static inline const char *str_enable_disable(bool v) { return v ? "enable" : "disable"; }
static inline const char *str_enabled_disabled(bool v) { return v ? "enabled" : "disabled"; }
static inline const char *str_true_false(bool v) { return v ? "true" : "false"; }
static inline const char *str_high_low(bool v) { return v ? "high" : "low"; }
static inline const char *str_read_write(bool v) { return v ? "read" : "write"; }
static inline const char *str_plural(size_t n) { return n == 1 ? "" : "s"; }
static inline const char *str_up_down(bool v) { return v ? "up" : "down"; }
#endif
