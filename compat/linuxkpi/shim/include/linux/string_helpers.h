/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_STRING_HELPERS_H
#define LKPI_LINUX_STRING_HELPERS_H
#include <linux/string.h>
#include <linux/string_choices.h>
enum string_size_units { STRING_UNITS_10, STRING_UNITS_2 };
void string_get_size(u64 size, u64 blk_size, enum string_size_units units, char *buf, int len);
#endif
