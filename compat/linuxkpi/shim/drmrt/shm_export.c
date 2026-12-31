// SPDX-License-Identifier: GPL-2.0-only
// A dma-buf over the pages of a shared-memory object (kernel/gfx/drm/modfile/modshm.fi). The kernel holds a reference
// on the object until the dma-buf is released; shared-memory objects only grow, so the named frames stay valid.
#include <linux/dma-buf.h>
#include <linux/dma-mapping.h>
#include <linux/err.h>
#include <linux/errno.h>
#include <linux/fcntl.h>
#include <linux/mm.h>
#include <linux/scatterlist.h>
#include <linux/slab.h>
#include <linux/uaccess.h>
#include <osum/osum_if.h>
#include <osum/shmexport.h>

struct shm_buffer {
	unsigned long long cookie; /* the kernel's handle on the pinned object */
	unsigned long pages;
	unsigned long long frames[];
};

/*
 * No struct page: frames of user memory are not in the module's page map. Importers must use the DMA addresses, which
 * the dma-buf contract demands anyway (i915 and amdgpu do).
 */
static struct sg_table *shm_map(struct dma_buf_attachment *attach, enum dma_data_direction direction)
{
	struct shm_buffer *buffer = attach->dmabuf->priv;
	struct scatterlist *sg;
	struct sg_table *table = kzalloc(sizeof(*table), GFP_KERNEL);
	unsigned long i;

	if (!table || sg_alloc_table(table, (unsigned int)buffer->pages, GFP_KERNEL)) {
		kfree(table);
		return ERR_PTR(-ENOMEM);
	}
	for_each_sgtable_sg(table, sg, i) {
		sg_set_page(sg, NULL, PAGE_SIZE, 0);
		sg_dma_address(sg) = dma_map_resource(attach->dev, buffer->frames[i], PAGE_SIZE, direction, 0);
		sg_dma_len(sg) = PAGE_SIZE;
	}
	return table;
}

static void shm_unmap(struct dma_buf_attachment *attach, struct sg_table *table, enum dma_data_direction direction)
{
	struct scatterlist *sg;
	unsigned long i;

	for_each_sgtable_sg(table, sg, i)
		dma_unmap_resource(attach->dev, sg_dma_address(sg), PAGE_SIZE, direction, 0);
	sg_free_table(table);
	kfree(table);
}

static int shm_mmap(struct dma_buf *dmabuf, struct vm_area_struct *vma)
{
	struct shm_buffer *buffer = dmabuf->priv;
	unsigned long i;

	for (i = 0; i < vma_pages(vma); i++) {
		vm_fault_t fault = vmf_insert_pfn(vma, vma->vm_start + (i << PAGE_SHIFT),
						  buffer->frames[vma->vm_pgoff + i] >> PAGE_SHIFT);

		if (fault != VM_FAULT_NOPAGE)
			return -EFAULT;
	}
	return 0;
}

static void shm_free_buffer(struct shm_buffer *buffer)
{
	k_drm_fd(OSUM_DRM_FD_SHM_UNPIN, buffer->cookie, 0);
	kvfree(buffer);
}

static void shm_release(struct dma_buf *dmabuf)
{
	shm_free_buffer(dmabuf->priv);
}

static const struct dma_buf_ops shm_ops = {
	.map_dma_buf = shm_map,
	.unmap_dma_buf = shm_unmap,
	.mmap = shm_mmap,
	.release = shm_release,
};

/* Takes over the pin: on failure it is dropped here. */
static struct shm_buffer *shm_buffer_of(unsigned long long cookie)
{
	unsigned long pages = (unsigned long)k_drm_fd(OSUM_DRM_FD_SHM_PAGES, cookie, 0);
	struct shm_buffer *buffer = kvzalloc(struct_size(buffer, frames, pages), GFP_KERNEL);
	unsigned long i;

	if (!buffer) {
		k_drm_fd(OSUM_DRM_FD_SHM_UNPIN, cookie, 0);
		return ERR_PTR(-ENOMEM);
	}
	buffer->cookie = cookie;
	buffer->pages = pages;
	for (i = 0; i < pages; i++) {
		buffer->frames[i] = k_drm_fd(OSUM_DRM_FD_SHM_FRAME, cookie, i);
		if (!buffer->frames[i]) {
			shm_free_buffer(buffer);
			return ERR_PTR(-ENOMEM);
		}
	}
	return buffer;
}

static int export_buffer(struct shm_buffer *buffer)
{
	DEFINE_DMA_BUF_EXPORT_INFO(info);
	struct dma_buf *dmabuf;
	int fd;

	info.ops = &shm_ops;
	info.size = buffer->pages << PAGE_SHIFT;
	info.flags = O_RDWR;
	info.priv = buffer;
	dmabuf = dma_buf_export(&info);
	if (IS_ERR(dmabuf)) {
		shm_free_buffer(buffer);
		return (int)PTR_ERR(dmabuf);
	}
	fd = dma_buf_fd(dmabuf, O_CLOEXEC);
	if (fd < 0)
		dma_buf_put(dmabuf);
	return fd;
}

long lkpi_shm_export_ioctl(void *arg)
{
	struct osum_shm_export request;
	struct shm_buffer *buffer;
	long long cookie;

	if (copy_from_user(&request, (const void __user *)arg, sizeof(request)))
		return -EFAULT;
	if (request.flags || request.pad)
		return -EINVAL;
	cookie = (long long)k_drm_fd(OSUM_DRM_FD_SHM_PIN, (unsigned long long)request.shm_fd, 0);
	if (cookie < 0)
		return (long)cookie;
	buffer = shm_buffer_of((unsigned long long)cookie);
	if (IS_ERR(buffer))
		return PTR_ERR(buffer);
	request.dmabuf_fd = export_buffer(buffer);
	if (request.dmabuf_fd < 0)
		return request.dmabuf_fd;
	if (copy_to_user((void __user *)arg, &request, sizeof(request)))
		return -EFAULT;
	return 0;
}
