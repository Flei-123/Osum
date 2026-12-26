/* SPDX-License-Identifier: GPL-2.0-only */
/* File operations of a dma-buf descriptor (drmrt/dmabuf_file.c); private_data is the struct dma_buf. */
#ifndef OSUM_DMABUFFILE_H
#define OSUM_DMABUFFILE_H

#include <linux/fs.h>
#include <linux/poll.h>

struct vm_area_struct;

int lkpi_dmabuf_mmap(struct file *file, struct vm_area_struct *vma);
loff_t lkpi_dmabuf_llseek(struct file *file, loff_t offset, int whence);
__poll_t lkpi_dmabuf_poll(struct file *file, struct poll_table_struct *table);
long lkpi_dmabuf_ioctl(struct file *file, unsigned int cmd, unsigned long arg);

#endif
