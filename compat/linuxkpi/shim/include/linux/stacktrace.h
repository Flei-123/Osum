/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_STACKTRACE_H
#define LKPI_LINUX_STACKTRACE_H
#include <linux/types.h>

/* Only the debug variants of the DRM allocators record stacks; the shim has no unwinder. */
unsigned int stack_trace_save(unsigned long *store, unsigned int size, unsigned int skipnr);
void stack_trace_print(const unsigned long *trace, unsigned int nr_entries, int spaces);
int stack_trace_snprint(char *buf, size_t size, const unsigned long *entries, unsigned int nr_entries, int spaces);
#endif
