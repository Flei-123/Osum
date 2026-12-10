/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SEQ_FILE_H
#define LKPI_LINUX_SEQ_FILE_H
#include <linux/kernel.h>
struct seq_file { void *private; };
void seq_printf(struct seq_file *m, const char *fmt, ...);
void seq_puts(struct seq_file *m, const char *s);
#endif
