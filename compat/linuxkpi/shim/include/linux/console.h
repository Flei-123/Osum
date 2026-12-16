/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_CONSOLE_H
#define LKPI_LINUX_CONSOLE_H
#include <linux/types.h>
static inline void console_lock(void) { }
static inline void console_unlock(void) { }
static inline int console_trylock(void) { return 1; }
#endif
