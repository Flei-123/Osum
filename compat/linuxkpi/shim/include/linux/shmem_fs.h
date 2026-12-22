/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SHMEM_FS_H
#define LKPI_LINUX_SHMEM_FS_H
#include <linux/fs.h>
#include <linux/mm.h>
#include <linux/pagemap.h>
/* Shmem-backed pageable memory: the generic GPU core owns the pages, so these resolve into core buffer objects. */
struct vfsmount;
struct file *shmem_file_setup(const char *name, loff_t size, unsigned long flags);
struct file *shmem_file_setup_with_mnt(struct vfsmount *mnt, const char *name, loff_t size, unsigned long flags);
struct folio *shmem_read_folio_gfp(struct address_space *mapping, unsigned long index, gfp_t gfp);
struct page *shmem_read_mapping_page_gfp(struct address_space *mapping, unsigned long index, gfp_t gfp);
void shmem_truncate_range(struct inode *inode, loff_t start, loff_t end);
#define shmem_read_mapping_page(mapping, index) shmem_read_mapping_page_gfp(mapping, index, 0)
#endif
