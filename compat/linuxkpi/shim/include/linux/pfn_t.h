/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PFN_T_H
#define LKPI_LINUX_PFN_T_H
#include <linux/pfn.h>
typedef struct { u64 val; } pfn_t;
#define pfn_t_to_pfn(pfn) ((unsigned long)(pfn).val)
#endif
