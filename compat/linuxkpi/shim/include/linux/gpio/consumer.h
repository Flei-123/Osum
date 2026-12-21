/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_GPIO_CONSUMER_H
#define LKPI_LINUX_GPIO_CONSUMER_H
#include <linux/err.h>
struct device;
struct gpio_desc;
enum gpiod_flags { GPIOD_ASIS = 0, GPIOD_IN = 1, GPIOD_OUT_LOW = 3, GPIOD_OUT_HIGH = 7 };
/* No GPIO controller on the PCI GPUs: an optional line is simply absent. */
static inline struct gpio_desc *devm_gpiod_get(struct device *dev, const char *con_id, enum gpiod_flags flags) { (void)dev; (void)con_id; (void)flags; return ERR_PTR(-ENOSYS); }
static inline struct gpio_desc *devm_gpiod_get_index(struct device *dev, const char *con_id, unsigned int idx, enum gpiod_flags flags) { (void)dev; (void)con_id; (void)idx; (void)flags; return ERR_PTR(-ENOSYS); }
static inline struct gpio_desc *devm_gpiod_get_optional(struct device *dev, const char *con_id, enum gpiod_flags flags) { (void)dev; (void)con_id; (void)flags; return NULL; }
static inline void gpiod_set_value_cansleep(struct gpio_desc *desc, int value) { (void)desc; (void)value; }
static inline void gpiod_set_value(struct gpio_desc *desc, int value) { (void)desc; (void)value; }
#endif
