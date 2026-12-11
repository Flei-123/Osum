/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SYSCTL_H
#define LKPI_LINUX_SYSCTL_H
#include <linux/types.h>
#include <uapi/linux/sysctl.h>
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
#endif
