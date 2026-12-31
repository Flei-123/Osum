// SPDX-License-Identifier: GPL-2.0-only
// /dev/dri of a render driver: every open file, dma-buf, syncobj and sync file is a struct file in this module, the kernel holds
// one reference per descriptor and calls lkpi_drm_file_op (kernel/gfx/drm/modfile). The calls go through the file_operations of
// the unmodified Linux DRM core, so ioctl numbers, permissions and object lifetimes are Linux's.
#include <linux/anon_inodes.h>
#include <linux/errno.h>
#include <linux/file.h>
#include <linux/fs.h>
#include <linux/kernel.h>
#include <linux/mm.h>
#include <linux/poll.h>
#include <linux/slab.h>
#include <drm/drm_device.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem.h>
#include <drm/drm_ioctl.h>
#include <drm/drm_vma_manager.h>
#include <osum/cacheattr.h>
#include <osum/drmgem.h>
#include <osum/drmrt.h>
#include <osum/mapcapture.h>
#include <osum/osum_if.h>
#include <osum/shmexport.h>
#include "../src/lkpi.h"
#include "../src/lkpi_common.h"

#define MINORS_SCANNED 64U
/* include/linux/poll.h: what a file without ->poll answers. */
#ifndef DEFAULT_POLLMASK
#define DEFAULT_POLLMASK (EPOLLIN | EPOLLOUT | EPOLLRDNORM | EPOLLWRNORM)
#endif
/* Where a mapping "sits" while the driver sets it up; the kernel picks the real address. */
#define MAP_WINDOW 0x10000000UL
/* Bounds the page list a caller can ask for. */
#define MAP_BYTES_MAX (512UL << 20)

/* One driver serves the nodes; the kernel refuses a second registration. */
static struct drm_device *served;
static const struct lkpi_driver_hooks no_hooks;
static const struct lkpi_driver_hooks *hooks = &no_hooks;

static long node_open(int render)
{
	struct drm_minor *minor = render ? served->render : served->primary;
	struct file *file = anon_inode_getfile("dri", served->driver->fops, NULL, O_RDWR);
	int rc;

	if (IS_ERR(file))
		return PTR_ERR(file);
	file->f_inode->i_rdev = MKDEV(DRM_MAJOR, minor->index);
	rc = file->f_op->open(file->f_inode, file);
	if (!rc)
		return (long)file;
	/* Never opened: release() must not run. */
	file->f_op = NULL;
	fput(file);
	return rc;
}

static bool gave_up_wait(long result)
{
	return result == -EINTR || result == -ERESTARTSYS;
}

/* -ERESTARTSYS tells the kernel to sleep and call again with the time slept: nothing in here waits for the GPU. */
static long file_ioctl(struct file *file, unsigned int cmd, unsigned long arg, u64 slept_ns)
{
	bool signalled;
	long result;

	if (!file->f_op->unlocked_ioctl)
		return -ENOTTY;
	if (slept_ns && hooks->restart_ioctl)
		hooks->restart_ioctl(cmd, arg, slept_ns);
	lkpi_call_begin();
	result = cmd == OSUM_IOCTL_SHM_EXPORT ? lkpi_shm_export_ioctl((void *)arg) :
						file->f_op->unlocked_ioctl(file, cmd, arg);
	signalled = lkpi_call_end();
	if (!gave_up_wait(result))
		return result;
	return signalled ? -ERESTARTSYS : -EINTR;
}

static long file_read(struct file *file, char __user *buf, size_t len)
{
	long result;

	if (!file->f_op->read)
		return -EINVAL;
	/* The kernel does the waiting (modio.fi). */
	file->f_flags |= O_NONBLOCK;
	result = file->f_op->read(file, buf, len, &file->f_pos);
	file->f_flags &= ~O_NONBLOCK;
	return result;
}

static long file_seek(struct file *file, u64 offset, u64 whence)
{
	if (!file->f_op->llseek)
		return -ESPIPE;
	return file->f_op->llseek(file, (loff_t)offset, (int)whence);
}

static long file_poll(struct file *file)
{
	return file->f_op->poll ? (long)file->f_op->poll(file, NULL) : (long)DEFAULT_POLLMASK;
}

/* One mapping in a user process; the kernel copies the page list and hands the mapping back with OSUM_DRMF_UNMAP. */
struct user_mapping {
	struct vm_area_struct vma;
	u64 pages[];
};

static void close_mapping(struct user_mapping *mapping)
{
	struct vm_area_struct *vma = &mapping->vma;

	if (vma->vm_ops && vma->vm_ops->close)
		vma->vm_ops->close(vma);
	if (vma->vm_file)
		fput(vma->vm_file);
	kvfree(mapping);
}

static int call_file_mmap(struct vm_area_struct *vma, void *file)
{
	return call_mmap(file, vma);
}

static long map_pages(struct file *file, u64 offset, u64 bytes, struct osum_drm_map *out)
{
	struct user_mapping *mapping;
	struct vm_area_struct *vma;
	int rc;

	if (bytes > MAP_BYTES_MAX)
		return -EINVAL;
	mapping = kvzalloc(struct_size(mapping, pages, bytes >> PAGE_SHIFT), GFP_KERNEL);
	if (!mapping)
		return -ENOMEM;
	vma = &mapping->vma;
	vma->vm_start = MAP_WINDOW;
	vma->vm_end = MAP_WINDOW + bytes;
	vma->vm_pgoff = offset >> PAGE_SHIFT;
	vma->vm_flags = VM_READ | VM_WRITE | VM_SHARED;
	vma->vm_page_prot = vm_get_page_prot(vma->vm_flags);
	vma->vm_file = get_file(file);
	rc = lkpi_map_capture(vma, call_file_mmap, file, mapping->pages);
	if (rc) {
		close_mapping(mapping);
		return rc;
	}
	out->kind = OSUM_DRM_MAP_PAGES;
	out->value = (unsigned long long)mapping->pages;
	out->pages = vma_pages(vma);
	out->cookie = (unsigned long long)mapping;
	out->attr = lkpi_cache_attr(vma->vm_page_prot);
	return 0;
}

/* Buffers of the generic core have their offsets from the core, not from the driver's offset manager (gem.c). */
static int map_core(struct file *file, u64 offset, u64 bytes, struct osum_drm_map *out)
{
	struct drm_gem_object *obj = lkpi_drm_gem_at_offset(offset);

	if (!obj || file->f_op != served->driver->fops)
		return 0;
	if (!drm_vma_node_is_allowed(&obj->vma_node, file->private_data))
		return -EACCES;
	if (bytes > obj->size)
		return -EINVAL;
	out->kind = OSUM_DRM_MAP_CORE;
	out->value = offset;
	out->pages = bytes >> PAGE_SHIFT;
	return 1;
}

static long file_mmap(struct file *file, u64 offset, u64 bytes, struct osum_drm_map *out)
{
	int core;

	if (!bytes || (offset | bytes) & (PAGE_SIZE - 1))
		return -EINVAL;
	core = map_core(file, offset, bytes, out);
	if (core)
		return core < 0 ? core : 0;
	return map_pages(file, offset, bytes, out);
}

/* The module's timers, work and polled interrupt only run while it is called (at the latest by OSUM_DRMF_TICK). */
static void pump(void)
{
	lkpi_irq_poll();
	lkpi_softirq_run();
	lkpi_time_tick();
}

void lkpi_driver_hooks_set(const struct lkpi_driver_hooks *driver_hooks)
{
	hooks = driver_hooks ? driver_hooks : &no_hooks;
}

const struct lkpi_driver_hooks *lkpi_driver_hooks_get(void)
{
	return hooks;
}

static long report_load(struct osum_gpu_load *load)
{
	if (!hooks->gpu_load || !served)
		return -EOPNOTSUPP;
	memset(load, 0, sizeof(*load));
	hooks->gpu_load(served, load);
	return 0;
}

static long run_op(u64 code, struct file *file, u64 a, u64 b, u64 c)
{
	switch (code) {
	case OSUM_DRMF_OPEN:
		return node_open((int)a);
	case OSUM_DRMF_RELEASE:
		fput(file);
		return 0;
	case OSUM_DRMF_IOCTL:
		return file_ioctl(file, (unsigned int)a, (unsigned long)b, c);
	case OSUM_DRMF_MMAP:
		return file_mmap(file, a, b, (struct osum_drm_map *)c);
	case OSUM_DRMF_READ:
		return file_read(file, (char __user *)a, (size_t)b);
	case OSUM_DRMF_POLL:
		return file_poll(file);
	case OSUM_DRMF_SEEK:
		return file_seek(file, a, b);
	case OSUM_DRMF_UNMAP:
		close_mapping((struct user_mapping *)file);
		return 0;
	case OSUM_DRMF_LOAD:
		return report_load((struct osum_gpu_load *)a);
	case OSUM_DRMF_TICK:
		return 0; /* pump() did it */
	case OSUM_DRMF_HEAP:
		return (long)lkpi_heap_used();
	default:
		return -EINVAL;
	}
}

static long lkpi_drm_file_op(u64 code, u64 file, u64 a, u64 b, u64 c)
{
	long result;

	pump();
	result = run_op(code, (struct file *)file, a, b, c);
	lkpi_rcu_flush();
	return result;
}

static struct drm_device *render_device(void)
{
	unsigned int id;

	for (id = 0; id < MINORS_SCANNED; id++) {
		struct drm_minor *minor = drm_minor_acquire(&drm_minors_xa, id);
		struct drm_device *dev;

		if (IS_ERR(minor))
			continue;
		dev = minor->dev;
		if (drm_core_check_feature(dev, DRIVER_RENDER) && dev->primary && dev->render)
			drm_dev_get(dev);
		else
			dev = NULL;
		drm_minor_release(minor);
		if (dev)
			return dev;
	}
	return NULL;
}

int lkpi_drm_files_attach(void)
{
	struct osum_drm_files ops = { .op = (unsigned long long)lkpi_drm_file_op };

	if (served)
		return -EBUSY;
	served = render_device();
	if (!served)
		return -ENODEV;
	ops.tag = (unsigned long long)served;
	if (!k_drm_files_register(&ops)) {
		drm_dev_put(served);
		served = NULL;
		return -EBUSY;
	}
	_printk("lkpi: /dev/dri served by %s\n", served->driver->name);
	return 0;
}

void lkpi_drm_files_detach(void)
{
	if (!served)
		return;
	k_drm_files_unregister((unsigned long long)served);
	drm_dev_put(served);
	served = NULL;
}
