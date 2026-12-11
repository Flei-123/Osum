/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SYSCTL_H
#define LKPI_LINUX_SYSCTL_H
#include <linux/types.h>
#if __has_include(<uapi/linux/sysctl.h>)
#include <uapi/linux/sysctl.h>
#endif
/* No /proc/sys tree: tables are accepted by the runtime and never exposed. */
struct ctl_table;
struct ctl_table_poll;
struct ctl_table_header;
typedef int proc_handler(const struct ctl_table *ctl, int write, void *buffer, size_t *lenp, loff_t *ppos);
struct ctl_table {
	const char *procname;
	void *data;
	int maxlen;
	umode_t mode;
	proc_handler *proc_handler;
	struct ctl_table_poll *poll;
	void *extra1;
	void *extra2;
};
proc_handler proc_dointvec;
proc_handler proc_dointvec_minmax;
proc_handler proc_douintvec_minmax;
struct ctl_table_header *register_sysctl(const char *path, struct ctl_table *table);
void unregister_sysctl_table(struct ctl_table_header *header);
/* Shared min/max bounds of ctl_table entries (kernel/sysctl.c sysctl_vals, same order). */
extern const int sysctl_vals[];
#define SYSCTL_ZERO ((void *)&sysctl_vals[0])
#define SYSCTL_ONE ((void *)&sysctl_vals[1])
#define SYSCTL_TWO ((void *)&sysctl_vals[2])
#define SYSCTL_THREE ((void *)&sysctl_vals[3])
#define SYSCTL_FOUR ((void *)&sysctl_vals[4])
#define SYSCTL_ONE_HUNDRED ((void *)&sysctl_vals[5])
#define SYSCTL_TWO_HUNDRED ((void *)&sysctl_vals[6])
#define SYSCTL_ONE_THOUSAND ((void *)&sysctl_vals[7])
#define SYSCTL_THREE_THOUSAND ((void *)&sysctl_vals[8])
#define SYSCTL_INT_MAX ((void *)&sysctl_vals[9])
#define SYSCTL_NEG_ONE ((void *)&sysctl_vals[11])
#endif
