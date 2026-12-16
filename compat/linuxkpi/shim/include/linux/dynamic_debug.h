/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_DYNAMIC_DEBUG_H
#define LKPI_LINUX_DYNAMIC_DEBUG_H
#include <linux/kernel.h>

/* The Linux header with CONFIG_DYNAMIC_DEBUG off: debug messages are type-checked and compiled out. */
#define DYNAMIC_DEBUG_BRANCH(descriptor) false
#define DECLARE_DYNDBG_CLASSMAP(...)
#define dynamic_pr_debug(fmt, ...) do { if (0) printk(KERN_DEBUG fmt, ##__VA_ARGS__); } while (0)
#define dynamic_dev_dbg(dev, fmt, ...) do { if (0) printk(KERN_DEBUG fmt, ##__VA_ARGS__); } while (0)
#endif
