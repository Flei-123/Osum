/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_FPU_API_H
#define LKPI_ASM_FPU_API_H
#include <linux/preempt.h>
void kernel_fpu_begin(void);
void kernel_fpu_end(void);
#endif
