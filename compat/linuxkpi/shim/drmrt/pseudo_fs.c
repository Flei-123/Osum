// SPDX-License-Identifier: GPL-2.0-only
// Kernel-internal pseudo file systems: drm_drv.c takes one anonymous inode per device from such a mount, whose i_mapping is
// the address space all mmaps of the device share.
#include <linux/errno.h>
#include <linux/fs.h>
#include <linux/mount.h>
#include <linux/pseudo_fs.h>
#include <linux/slab.h>

struct pseudo_mount {
	struct vfsmount mnt;
	struct super_block sb;
	struct pseudo_fs_context ctx;
};

struct anon_inode {
	struct inode inode;
	struct address_space mapping;
};

struct pseudo_fs_context *init_pseudo(struct fs_context *fc, unsigned long magic)
{
	struct pseudo_fs_context *ctx = fc->fs_private;

	ctx->magic = magic;
	return ctx;
}

static struct vfsmount *mount_pseudo(struct file_system_type *type)
{
	struct pseudo_mount *m = kzalloc(sizeof(*m), GFP_KERNEL);
	struct fs_context fc;
	int ret;

	if (!m)
		return ERR_PTR(-ENOMEM);
	fc.fs_private = &m->ctx;
	ret = type->init_fs_context(&fc);
	if (ret) {
		kfree(m);
		return ERR_PTR(ret);
	}
	m->sb.s_type = type;
	m->mnt.mnt_sb = &m->sb;
	return &m->mnt;
}

void kern_unmount(struct vfsmount *mnt)
{
	if (IS_ERR_OR_NULL(mnt))
		return;
	if (mnt->mnt_sb->s_type->kill_sb)
		mnt->mnt_sb->s_type->kill_sb(mnt->mnt_sb);
	kfree(container_of(mnt, struct pseudo_mount, mnt));
}

void kill_anon_super(struct super_block *sb)
{
	sb->s_type = NULL;
}

int simple_pin_fs(struct file_system_type *type, struct vfsmount **mount, int *count)
{
	if (!*mount) {
		struct vfsmount *mnt = mount_pseudo(type);

		if (IS_ERR(mnt))
			return (int)PTR_ERR(mnt);
		*mount = mnt;
	}
	++*count;
	return 0;
}

void simple_release_fs(struct vfsmount **mount, int *count)
{
	struct vfsmount *mnt = *mount;

	if (--*count)
		return;
	*mount = NULL;
	kern_unmount(mnt);
}

struct inode *alloc_anon_inode(struct super_block *sb)
{
	struct anon_inode *anon = kzalloc(sizeof(*anon), GFP_KERNEL);

	(void)sb;
	if (!anon)
		return ERR_PTR(-ENOMEM);
	anon->inode.i_mapping = &anon->mapping;
	anon->mapping.host = &anon->inode;
	return &anon->inode;
}

void iput(struct inode *inode)
{
	if (inode)
		kfree(container_of(inode, struct anon_inode, inode));
}
