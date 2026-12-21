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
/* CONFIG_RELAY=n: no relay channels (only used by debugfs GuC log capture). */
struct rchan { size_t subbuf_size; size_t n_subbufs; };
struct rchan_buf { void *data; size_t offset; };
static inline struct rchan *relay_open(const char *base_filename, struct dentry *parent, size_t subbuf_size,
				       size_t n_subbufs, const struct rchan_callbacks *cb, void *private_data)
{
	(void)base_filename; (void)parent; (void)subbuf_size; (void)n_subbufs; (void)cb; (void)private_data;
	return NULL;
}
static inline void relay_close(struct rchan *chan) { (void)chan; }
static inline void relay_flush(struct rchan *chan) { (void)chan; }
static inline int relay_buf_full(struct rchan_buf *buf) { (void)buf; return 0; }
static inline size_t relay_switch_subbuf(struct rchan_buf *buf, size_t length) { (void)buf; (void)length; return 0; }
#endif
