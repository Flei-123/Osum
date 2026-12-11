/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_PTRACE_H
#define LKPI_ASM_PTRACE_H
#include <linux/types.h>
/* Register snapshot handed to fault/NMI paths; the shim never builds one, drivers only pass the pointer on. */
struct pt_regs { unsigned long ip; unsigned long sp; unsigned long flags; };
#endif
