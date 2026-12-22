/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_INIT_H
#define LKPI_LINUX_INIT_H
/* __init and __exit live in types.h. */
#include <linux/types.h>
#ifdef LKPI_MULTI_INIT
#define postcore_initcall(fn) extern int lkpi_init_##fn(void) __attribute__((alias(#fn)))
#define subsys_initcall(fn) extern int lkpi_init_##fn(void) __attribute__((alias(#fn)))
#endif
#endif
