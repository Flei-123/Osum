/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_VGA_H
#define LKPI_ASM_VGA_H
#include <linux/io.h>
#define VGA_MAP_MEM(x, s) ((unsigned long)ioremap((x), (s)))
#endif
