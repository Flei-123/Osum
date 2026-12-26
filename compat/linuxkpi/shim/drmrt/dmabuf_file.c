// SPDX-License-Identifier: GPL-2.0-only
// What a process does with a dma-buf descriptor: mmap, lseek for the size, poll for the rendering queued on the buffer, and the
// ioctls that bracket CPU access or trade the implicit fences for a sync file (Linux drivers/dma-buf/dma-buf.c).
#include <linux/dma-buf.h>
#include <linux/dma-fence-unwrap.h>
#include <linux/dma-resv.h>
#include <linux/errno.h>
#include <linux/file.h>
#include <linux/mm.h>
#include <linux/sync_file.h>
#include <linux/uaccess.h>
#include <uapi/linux/dma-buf.h>
#include <osum/dmabuffile.h>

int lkpi_dmabuf_mmap(struct file *file, struct vm_area_struct *vma)
{
	struct dma_buf *dmabuf = file->private_data;

	if (!dmabuf->ops->mmap)
		return -EINVAL;
	if (vma->vm_pgoff + vma_pages(vma) > dmabuf->size >> PAGE_SHIFT)
		return -EINVAL;
	return dmabuf->ops->mmap(dmabuf, vma);
}

/* Only the size is worth asking for: SEEK_END with 0, and SEEK_SET back to 0. */
loff_t lkpi_dmabuf_llseek(struct file *file, loff_t offset, int whence)
{
	struct dma_buf *dmabuf = file->private_data;

	if (offset || (whence != SEEK_END && whence != SEEK_SET))
		return -EINVAL;
	return whence == SEEK_END ? (loff_t)dmabuf->size : 0;
}

/* Readable once every write to the buffer is done, writable once every access is. */
__poll_t lkpi_dmabuf_poll(struct file *file, struct poll_table_struct *table)
{
	struct dma_buf *dmabuf = file->private_data;
	__poll_t events = 0;

	(void)table;
	if (dma_resv_test_signaled(dmabuf->resv, dma_resv_usage_rw(false)))
		events |= EPOLLIN;
	if (dma_resv_test_signaled(dmabuf->resv, dma_resv_usage_rw(true)))
		events |= EPOLLOUT;
	return events;
}

static long sync_cpu_access(struct dma_buf *dmabuf, const void __user *user)
{
	static const enum dma_data_direction directions[] = {
		[DMA_BUF_SYNC_READ] = DMA_FROM_DEVICE,
		[DMA_BUF_SYNC_WRITE] = DMA_TO_DEVICE,
		[DMA_BUF_SYNC_RW] = DMA_BIDIRECTIONAL,
	};
	struct dma_buf_sync sync;
	enum dma_data_direction direction;

	if (copy_from_user(&sync, user, sizeof(sync)))
		return -EFAULT;
	if ((sync.flags & ~DMA_BUF_SYNC_VALID_FLAGS_MASK) || !(sync.flags & DMA_BUF_SYNC_RW))
		return -EINVAL;
	direction = directions[sync.flags & DMA_BUF_SYNC_RW];
	if (sync.flags & DMA_BUF_SYNC_END)
		return dma_buf_end_cpu_access(dmabuf, direction);
	return dma_buf_begin_cpu_access(dmabuf, direction);
}

static struct sync_file *sync_file_of(struct dma_buf *dmabuf, enum dma_resv_usage usage)
{
	struct dma_fence *fence = NULL;
	struct sync_file *sync_file;
	int rc = dma_resv_get_singleton(dmabuf->resv, usage, &fence);

	if (rc)
		return ERR_PTR(rc);
	if (!fence)
		fence = dma_fence_get_stub();
	sync_file = sync_file_create(fence);
	dma_fence_put(fence);
	return sync_file ? sync_file : ERR_PTR(-ENOMEM);
}

static long export_sync_file(struct dma_buf *dmabuf, void __user *user)
{
	struct dma_buf_export_sync_file arg;
	struct sync_file *sync_file;
	int fd;

	if (copy_from_user(&arg, user, sizeof(arg)))
		return -EFAULT;
	if ((arg.flags & ~DMA_BUF_SYNC_RW) || !(arg.flags & DMA_BUF_SYNC_RW))
		return -EINVAL;
	fd = get_unused_fd_flags(O_CLOEXEC);
	if (fd < 0)
		return fd;
	sync_file = sync_file_of(dmabuf, dma_resv_usage_rw(arg.flags & DMA_BUF_SYNC_WRITE));
	if (IS_ERR(sync_file)) {
		put_unused_fd(fd);
		return PTR_ERR(sync_file);
	}
	arg.fd = fd;
	if (copy_to_user(user, &arg, sizeof(arg))) {
		fput(sync_file->file);
		put_unused_fd(fd);
		return -EFAULT;
	}
	fd_install(fd, sync_file->file);
	return 0;
}

static int add_fences(struct dma_resv *resv, struct dma_fence *fence, enum dma_resv_usage usage)
{
	struct dma_fence_unwrap iter;
	struct dma_fence *part;
	unsigned int count = 0;
	int rc;

	dma_fence_unwrap_for_each(part, &iter, fence)
		count++;
	if (!count)
		return 0;
	dma_resv_lock(resv, NULL);
	rc = dma_resv_reserve_fences(resv, count);
	if (!rc) {
		dma_fence_unwrap_for_each(part, &iter, fence)
			dma_resv_add_fence(resv, part, usage);
	}
	dma_resv_unlock(resv);
	return rc;
}

static long import_sync_file(struct dma_buf *dmabuf, const void __user *user)
{
	struct dma_buf_import_sync_file arg;
	enum dma_resv_usage usage;
	struct dma_fence *fence;
	int rc;

	if (copy_from_user(&arg, user, sizeof(arg)))
		return -EFAULT;
	if ((arg.flags & ~DMA_BUF_SYNC_RW) || !(arg.flags & DMA_BUF_SYNC_RW))
		return -EINVAL;
	fence = sync_file_get_fence(arg.fd);
	if (!fence)
		return -EINVAL;
	usage = (arg.flags & DMA_BUF_SYNC_WRITE) ? DMA_RESV_USAGE_WRITE : DMA_RESV_USAGE_READ;
	rc = add_fences(dmabuf->resv, fence, usage);
	dma_fence_put(fence);
	return rc;
}

long lkpi_dmabuf_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct dma_buf *dmabuf = file->private_data;

	switch (cmd) {
	case DMA_BUF_IOCTL_SYNC:
		return sync_cpu_access(dmabuf, (const void __user *)arg);
	case DMA_BUF_IOCTL_EXPORT_SYNC_FILE:
		return export_sync_file(dmabuf, (void __user *)arg);
	case DMA_BUF_IOCTL_IMPORT_SYNC_FILE:
		return import_sync_file(dmabuf, (const void __user *)arg);
	default:
		return -ENOTTY;
	}
}
