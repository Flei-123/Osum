/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MOUNT_H
#define LKPI_LINUX_MOUNT_H
#include <linux/fs.h>
struct super_block { struct file_system_type *s_type; };
struct vfsmount { struct super_block *mnt_sb; };
struct vfsmount *vfs_kern_mount(struct file_system_type *type, int flags, const char *name, void *data);
void kern_unmount(struct vfsmount *mnt);
int simple_pin_fs(struct file_system_type *type, struct vfsmount **mount, int *count);
void simple_release_fs(struct vfsmount **mount, int *count);
#endif
