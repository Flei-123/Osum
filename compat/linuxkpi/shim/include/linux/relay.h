/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_RELAY_H
#define LKPI_LINUX_RELAY_H
#include <linux/types.h>
struct rchan;
struct rchan_buf;
struct file_operations;
extern const struct file_operations relay_file_operations;
struct dentry;
struct rchan_callbacks {
	int (*subbuf_start)(struct rchan_buf *buf, void *subbuf, void *prev_subbuf, size_t prev_padding);
	struct dentry *(*create_buf_file)(const char *filename, struct dentry *parent, umode_t mode, struct rchan_buf *buf, int *is_global);
	int (*remove_buf_file)(struct dentry *dentry);
};
#endif
