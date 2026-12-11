/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_REGULATOR_CONSUMER_H
#define LKPI_LINUX_REGULATOR_CONSUMER_H
#include <linux/err.h>
struct device;
struct regulator;
/* No regulator framework: an optional supply is absent, enabling the absent one succeeds. */
static inline struct regulator *devm_regulator_get_optional(struct device *dev, const char *id) { (void)dev; (void)id; return ERR_PTR(-ENODEV); }
static inline int regulator_enable(struct regulator *regulator) { (void)regulator; return 0; }
static inline int regulator_disable(struct regulator *regulator) { (void)regulator; return 0; }
#endif
