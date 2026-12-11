/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_FAULT_INJECT_H
#define LKPI_LINUX_FAULT_INJECT_H
#include <linux/types.h>
/* CONFIG_FAULT_INJECTION=n. */
struct fault_attr { unsigned long probability; };
#define DECLARE_FAULT_ATTR(name) struct fault_attr name = { 0 }
static inline bool should_fail(struct fault_attr *attr, ssize_t size) { (void)attr; (void)size; return false; }
#endif
