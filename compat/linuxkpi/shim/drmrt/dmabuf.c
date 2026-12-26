// SPDX-License-Identifier: GPL-2.0-only
// Linux dma-buf core runtime for DRM PRIME buffer sharing: export, refcounting via anon_inode file,
// attachment/detachment, scatterlist mapping and CPU access bracketing. What a process does with the descriptor itself
// (mmap, poll, lseek, sync ioctls) is in dmabuf_file.c.
#include <linux/anon_inodes.h>
#include <linux/dma-buf.h>
#include <linux/dma-resv.h>
#include <linux/err.h>
#include <linux/file.h>
#include <linux/fs.h>
#include <linux/slab.h>
#include <osum/dmabuffile.h>

static int dmabuf_file_release(struct inode *inode, struct file *file)
{
	struct dma_buf *dmabuf = file ? file->private_data : NULL;

	(void)inode;
	if (!dmabuf)
		return 0;
	if (dmabuf->ops && dmabuf->ops->release)
		dmabuf->ops->release(dmabuf);
	if (dmabuf->resv == (struct dma_resv *)(dmabuf + 1))
		dma_resv_fini(dmabuf->resv);
	kfree(dmabuf);
	return 0;
}

static const struct file_operations dmabuf_fops = {
	.release = dmabuf_file_release,
	.mmap = lkpi_dmabuf_mmap,
	.llseek = lkpi_dmabuf_llseek,
	.poll = lkpi_dmabuf_poll,
	.unlocked_ioctl = lkpi_dmabuf_ioctl,
};

struct dma_buf *dma_buf_export(const struct dma_buf_export_info *exp_info)
{
	struct dma_buf *dmabuf;
	struct file *file;
	size_t alloc_size = sizeof(*dmabuf);

	if (!exp_info || !exp_info->ops || !exp_info->ops->map_dma_buf ||
	    !exp_info->ops->unmap_dma_buf || !exp_info->ops->release)
		return ERR_PTR(-EINVAL);
	if (!exp_info->resv)
		alloc_size += sizeof(struct dma_resv);
	dmabuf = kzalloc(alloc_size, GFP_KERNEL);
	if (!dmabuf)
		return ERR_PTR(-ENOMEM);
	dmabuf->priv = exp_info->priv;
	dmabuf->ops = exp_info->ops;
	dmabuf->size = exp_info->size;
	dmabuf->exp_name = exp_info->exp_name;
	dmabuf->owner = exp_info->owner;
	INIT_LIST_HEAD(&dmabuf->attachments);
	if (exp_info->resv) {
		dmabuf->resv = exp_info->resv;
	} else {
		dmabuf->resv = (struct dma_resv *)(dmabuf + 1);
		dma_resv_init(dmabuf->resv);
	}
	file = anon_inode_getfile("dmabuf", &dmabuf_fops, dmabuf, exp_info->flags);
	if (IS_ERR(file)) {
		if (!exp_info->resv)
			dma_resv_fini(dmabuf->resv);
		kfree(dmabuf);
		return ERR_CAST(file);
	}
	file->f_inode->i_size = (loff_t)exp_info->size;
	dmabuf->file = file;
	return dmabuf;
}

int dma_buf_fd(struct dma_buf *dmabuf, int flags)
{
	int fd;

	if (!dmabuf || !dmabuf->file)
		return -EINVAL;
	fd = get_unused_fd_flags((unsigned int)flags);
	if (fd < 0)
		return fd;
	fd_install((unsigned int)fd, dmabuf->file);
	return fd;
}

struct dma_buf *dma_buf_get(int fd)
{
	struct file *file = fget((unsigned int)fd);

	if (!file)
		return ERR_PTR(-EBADF);
	if (file->f_op != &dmabuf_fops) {
		fput(file);
		return ERR_PTR(-EINVAL);
	}
	return file->private_data;
}

void dma_buf_put(struct dma_buf *dmabuf)
{
	if (dmabuf && dmabuf->file)
		fput(dmabuf->file);
}

struct dma_buf_attachment *dma_buf_attach(struct dma_buf *dmabuf, struct device *dev)
{
	struct dma_buf_attachment *attach;
	int ret;

	if (!dmabuf || !dev)
		return ERR_PTR(-EINVAL);
	attach = kzalloc(sizeof(*attach), GFP_KERNEL);
	if (!attach)
		return ERR_PTR(-ENOMEM);
	attach->dev = dev;
	attach->dmabuf = dmabuf;
	INIT_LIST_HEAD(&attach->node);
	if (dmabuf->ops->attach) {
		ret = dmabuf->ops->attach(dmabuf, attach);
		if (ret) {
			kfree(attach);
			return ERR_PTR(ret);
		}
	}
	list_add(&attach->node, &dmabuf->attachments);
	return attach;
}

void dma_buf_detach(struct dma_buf *dmabuf, struct dma_buf_attachment *attach)
{
	if (!dmabuf || !attach)
		return;
	list_del(&attach->node);
	if (dmabuf->ops->detach)
		dmabuf->ops->detach(dmabuf, attach);
	kfree(attach);
}

struct sg_table *dma_buf_map_attachment(struct dma_buf_attachment *attach, enum dma_data_direction direction)
{
	if (!attach || !attach->dmabuf)
		return ERR_PTR(-EINVAL);
	return attach->dmabuf->ops->map_dma_buf(attach, direction);
}

void dma_buf_unmap_attachment(struct dma_buf_attachment *attach, struct sg_table *sg_table, enum dma_data_direction direction)
{
	if (!attach || !attach->dmabuf || !sg_table)
		return;
	attach->dmabuf->ops->unmap_dma_buf(attach, sg_table, direction);
}

struct sg_table *dma_buf_map_attachment_unlocked(struct dma_buf_attachment *attach, enum dma_data_direction direction)
{
	struct sg_table *sgt;

	if (!attach || !attach->dmabuf)
		return ERR_PTR(-EINVAL);
	dma_resv_lock(attach->dmabuf->resv, NULL);
	sgt = dma_buf_map_attachment(attach, direction);
	dma_resv_unlock(attach->dmabuf->resv);
	return sgt;
}

void dma_buf_unmap_attachment_unlocked(struct dma_buf_attachment *attach, struct sg_table *sg_table, enum dma_data_direction direction)
{
	if (!attach || !attach->dmabuf || !sg_table)
		return;
	dma_resv_lock(attach->dmabuf->resv, NULL);
	dma_buf_unmap_attachment(attach, sg_table, direction);
	dma_resv_unlock(attach->dmabuf->resv);
}

/* As in Linux, every mapping of a buffer shares the exporter's first one; the caller holds the reservation lock. */
int dma_buf_vmap(struct dma_buf *dmabuf, struct iosys_map *map)
{
	int ret;

	iosys_map_clear(map);
	if (!dmabuf || !dmabuf->ops->vmap)
		return -EINVAL;
	if (!dmabuf->vmapping_counter) {
		ret = dmabuf->ops->vmap(dmabuf, &dmabuf->vmap_ptr);
		if (ret)
			return ret;
	}
	dmabuf->vmapping_counter++;
	*map = dmabuf->vmap_ptr;
	return 0;
}

void dma_buf_vunmap(struct dma_buf *dmabuf, struct iosys_map *map)
{
	if (!dmabuf || !dmabuf->vmapping_counter || --dmabuf->vmapping_counter)
		return;
	if (dmabuf->ops->vunmap)
		dmabuf->ops->vunmap(dmabuf, map);
	iosys_map_clear(&dmabuf->vmap_ptr);
}

int dma_buf_begin_cpu_access(struct dma_buf *dmabuf, enum dma_data_direction direction)
{
	bool write = direction == DMA_BIDIRECTIONAL || direction == DMA_TO_DEVICE;
	long left;
	int ret = 0;

	if (!dmabuf)
		return -EINVAL;
	if (dmabuf->ops->begin_cpu_access)
		ret = dmabuf->ops->begin_cpu_access(dmabuf, direction);
	if (ret)
		return ret;
	/* As in Linux: the CPU sees the buffer only after the rendering queued on it. */
	left = dma_resv_wait_timeout(dmabuf->resv, dma_resv_usage_rw(write), true, MAX_SCHEDULE_TIMEOUT);
	return left < 0 ? (int)left : 0;
}

int dma_buf_end_cpu_access(struct dma_buf *dmabuf, enum dma_data_direction direction)
{
	if (!dmabuf)
		return -EINVAL;
	if (dmabuf->ops->end_cpu_access)
		return dmabuf->ops->end_cpu_access(dmabuf, direction);
	return 0;
}
