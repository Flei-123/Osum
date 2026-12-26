// SPDX-License-Identifier: GPL-2.0-only
/*
 * The Linux uAPI of the test package lkpi-fakeuapi: driver ioctls on the unmodified DRM core, so that ring 3 can drive a render
 * driver through /dev/dri the way it drives i915 (gate drmfiles): GETPARAM through a user pointer, both kinds of GEM storage,
 * an event for read/poll and a late fence for sync files.
 */
#include <linux/dma-fence.h>
#include <linux/ktime.h>
#include <linux/math64.h>
#include <linux/slab.h>
#include <linux/uaccess.h>
#include <linux/workqueue.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem.h>
#include <drm/drm_ioctl.h>
#include <drm/drm_syncobj.h>
#include <osum/drmgem.h>
#include <osum/drmrt.h>
#include <osum/osum_if.h>
#include "fakegc.h"
#include "fakeuapi.h"

#define PAGE_BUFFER_MAX (1UL << 20)

/* No two pages of a buffer are neighbours in memory: a mapping made from the first address alone would show the wrong ones. */
#define PAGE_STRIDE 2

struct page_bo {
	struct drm_gem_object base;
	struct page *pages;
	unsigned int order;
};

struct late_event {
	struct drm_pending_event base;
	struct fakegc_uapi_event event;
};

/* One event and one fence may be outstanding; the test waits for each before asking again. */
static struct late_event *pending_event;
static struct drm_device *event_device;
static struct dma_fence *pending_fence;
static unsigned int page_buffers;

static void uapi_load(struct drm_device *dev, struct osum_gpu_load *load)
{
	(void)dev;
	load->device = FAKEGC_LOAD_DEVICE;
	load->now_ns = ktime_get_ns();
	load->busy_ns[0] = div_u64(load->now_ns, FAKEGC_LOAD_SHARE);
}
static struct page_bo *newest_bo;
static DEFINE_SPINLOCK(fence_lock);

static void page_bo_free(struct drm_gem_object *obj)
{
	struct page_bo *bo = container_of(obj, struct page_bo, base);

	drm_gem_object_release(obj);
	__free_pages(bo->pages, bo->order);
	if (newest_bo == bo)
		newest_bo = NULL;
	kfree(bo);
	page_buffers--;
}

static struct page *page_bo_page(struct page_bo *bo, unsigned long index)
{
	return bo->pages + index * PAGE_STRIDE;
}

static int pages_in_order(struct page_bo *bo)
{
	unsigned long count = bo ? bo->base.size >> PAGE_SHIFT : 0;
	unsigned long i;

	for (i = 0; i < count; i++) {
		if (*(u32 *)page_address(page_bo_page(bo, i)) != i + 1)
			break;
	}
	return (int)i;
}

static vm_fault_t page_bo_fault(struct vm_fault *vmf)
{
	struct page_bo *bo = container_of(vmf->vma->vm_private_data, struct page_bo, base);
	unsigned long index = (vmf->address - vmf->vma->vm_start) >> PAGE_SHIFT;

	return vmf_insert_pfn(vmf->vma, vmf->address, page_to_pfn(page_bo_page(bo, index)));
}

static const struct vm_operations_struct page_bo_vm_ops = {
	.fault = page_bo_fault,
	.open = drm_gem_vm_open,
	.close = drm_gem_vm_close,
};

static const struct drm_gem_object_funcs page_bo_funcs = {
	.free = page_bo_free,
	.vm_ops = &page_bo_vm_ops,
};

static struct drm_gem_object *page_bo_create(struct drm_device *dev, size_t size)
{
	struct page_bo *bo = kzalloc(sizeof(*bo), GFP_KERNEL);
	int rc;

	if (!bo)
		return ERR_PTR(-ENOMEM);
	bo->order = get_order(size * PAGE_STRIDE);
	bo->pages = alloc_pages(GFP_KERNEL, bo->order);
	if (!bo->pages) {
		kfree(bo);
		return ERR_PTR(-ENOMEM);
	}
	/* User space sees these pages: nothing of an earlier owner may be in them. */
	memset(page_address(bo->pages), 0, PAGE_SIZE << bo->order);
	bo->base.funcs = &page_bo_funcs;
	drm_gem_private_object_init(dev, &bo->base, size);
	rc = drm_gem_create_mmap_offset(&bo->base);
	if (rc) {
		__free_pages(bo->pages, bo->order);
		kfree(bo);
		return ERR_PTR(rc);
	}
	page_buffers++;
	newest_bo = bo;
	return &bo->base;
}

static int uapi_getparam(struct drm_device *dev, void *data, struct drm_file *file)
{
	struct fakegc_getparam *args = data;
	int value;

	(void)dev;
	(void)file;
	if (args->param == FAKEGC_PARAM_VENDOR)
		value = FAKEGC_VENDOR_VALUE;
	else if (args->param == FAKEGC_PARAM_PAGE_BUFFERS)
		value = (int)page_buffers;
	else if (args->param == FAKEGC_PARAM_PAGES_IN_ORDER)
		value = pages_in_order(newest_bo);
	else
		return -EINVAL;
	return copy_to_user(u64_to_user_ptr(args->value), &value, sizeof(value)) ? -EFAULT : 0;
}

static int uapi_gem_create(struct drm_device *dev, void *data, struct drm_file *file)
{
	struct fakegc_gem_create *args = data;
	struct drm_gem_object *obj;
	int rc;

	if (!args->size || args->size > PAGE_BUFFER_MAX || args->kind > FAKEGC_BO_PAGES)
		return -EINVAL;
	args->size = PAGE_ALIGN(args->size);
	obj = args->kind == FAKEGC_BO_PAGES ? page_bo_create(dev, args->size) : fakegc_bo_create(dev, args->size);
	if (IS_ERR(obj))
		return (int)PTR_ERR(obj);
	rc = drm_gem_handle_create(file, obj, &args->handle);
	/* The handle holds the object from here on. */
	drm_gem_object_put(obj);
	return rc;
}

static int uapi_gem_mmap_offset(struct drm_device *dev, void *data, struct drm_file *file)
{
	struct fakegc_gem_map *args = data;
	struct drm_gem_object *obj = drm_gem_object_lookup(file, args->handle);

	(void)dev;
	if (!obj)
		return -ENOENT;
	args->offset = drm_vma_node_offset_addr(&obj->vma_node);
	drm_gem_object_put(obj);
	return 0;
}

static void send_late_event(struct work_struct *work)
{
	(void)work;
	if (pending_event)
		drm_send_event(event_device, &pending_event->base);
	pending_event = NULL;
}

static DECLARE_DELAYED_WORK(event_work, send_late_event);

static int uapi_event(struct drm_device *dev, void *data, struct drm_file *file)
{
	struct fakegc_event_args *args = data;
	struct late_event *late;
	int rc;

	if (pending_event)
		return -EBUSY;
	late = kzalloc(sizeof(*late), GFP_KERNEL);
	if (!late)
		return -ENOMEM;
	late->event.type = FAKEGC_EVENT_TYPE;
	late->event.length = sizeof(late->event);
	late->event.cookie = args->cookie;
	rc = drm_event_reserve_init(dev, file, &late->base, (struct drm_event *)&late->event);
	if (rc) {
		kfree(late);
		return rc;
	}
	pending_event = late;
	event_device = dev;
	schedule_delayed_work(&event_work, msecs_to_jiffies(args->delay_ms));
	return 0;
}

static const char *fence_name(struct dma_fence *fence)
{
	(void)fence;
	return "fakegc";
}

static const struct dma_fence_ops late_fence_ops = {
	.get_driver_name = fence_name,
	.get_timeline_name = fence_name,
};

static void signal_late_fence(struct work_struct *work)
{
	(void)work;
	if (!pending_fence)
		return;
	dma_fence_signal(pending_fence);
	dma_fence_put(pending_fence);
	pending_fence = NULL;
}

static DECLARE_DELAYED_WORK(fence_work, signal_late_fence);

static int uapi_fence(struct drm_device *dev, void *data, struct drm_file *file)
{
	struct fakegc_fence_args *args = data;
	struct drm_syncobj *syncobj;
	struct dma_fence *fence;

	(void)dev;
	if (pending_fence)
		return -EBUSY;
	syncobj = drm_syncobj_find(file, args->syncobj);
	if (!syncobj)
		return -ENOENT;
	fence = kzalloc(sizeof(*fence), GFP_KERNEL);
	if (fence) {
		dma_fence_init(fence, &late_fence_ops, &fence_lock, dma_fence_context_alloc(1), 1);
		drm_syncobj_replace_fence(syncobj, fence);
		pending_fence = fence;
		schedule_delayed_work(&fence_work, msecs_to_jiffies(args->delay_ms));
	}
	drm_syncobj_put(syncobj);
	return fence ? 0 : -ENOMEM;
}

/* Waits like i915's GEM_WAIT: a relative timeout, and the driver writes back what is left of it. */
static int uapi_wait(struct drm_device *dev, void *data, struct drm_file *file)
{
	struct fakegc_wait_args *args = data;
	struct drm_syncobj *syncobj = drm_syncobj_find(file, args->syncobj);
	struct dma_fence *fence = syncobj ? drm_syncobj_fence_get(syncobj) : NULL;
	ktime_t start = ktime_get();
	long left;

	(void)dev;
	if (syncobj)
		drm_syncobj_put(syncobj);
	if (!fence)
		return -ENOENT;
	args->attempts++;
	left = dma_fence_wait_timeout(fence, true, nsecs_to_jiffies(args->timeout_ns));
	dma_fence_put(fence);
	args->timeout_ns = lkpi_timeout_left(args->timeout_ns, ktime_to_ns(ktime_sub(ktime_get(), start)));
	if (left)
		return left < 0 ? (int)left : 0;
	/* Less than a jiffy is no time left, as in i915. */
	args->timeout_ns = 0;
	return -ETIME;
}

static void uapi_restart(unsigned int cmd, unsigned long arg, unsigned long long slept_ns)
{
	struct fakegc_wait_args __user *user = (void __user *)arg;
	long long timeout_ns;

	if (_IOC_NR(cmd) != DRM_COMMAND_BASE + FAKEGC_NR_WAIT || copy_from_user(&timeout_ns, &user->timeout_ns, sizeof(timeout_ns)))
		return;
	timeout_ns = lkpi_timeout_left(timeout_ns, slept_ns);
	if (copy_to_user(&user->timeout_ns, &timeout_ns, sizeof(timeout_ns)))
		return;
}

const struct lkpi_driver_hooks fakegc_uapi_hooks = {
	.gpu_load = uapi_load,
	.restart_ioctl = uapi_restart,
};

/* Work that falls due while no process uses the driver: only the kernel's tick can run it. */
static void quiet_work_ran(struct work_struct *work)
{
	(void)work;
	pr_info("fakegc: work ran without a caller\n");
}
static DECLARE_DELAYED_WORK(quiet_work, quiet_work_ran);

void fakegc_uapi_start(void)
{
	schedule_delayed_work(&quiet_work, msecs_to_jiffies(FAKEGC_QUIET_WORK_MS));
}

/* Before the device goes: nothing may run into it later. */
void fakegc_uapi_stop(void)
{
	cancel_delayed_work_sync(&quiet_work);
	cancel_delayed_work_sync(&event_work);
	cancel_delayed_work_sync(&fence_work);
	send_late_event(NULL);
	signal_late_fence(NULL);
}

#define UAPI_IOCTL(nr, type, handler) \
	[nr] = { .cmd = DRM_IOWR(DRM_COMMAND_BASE + nr, type), .func = handler, .flags = DRM_RENDER_ALLOW, .name = #handler }

const struct drm_ioctl_desc fakegc_uapi_ioctls[] = {
	UAPI_IOCTL(FAKEGC_NR_GETPARAM, struct fakegc_getparam, uapi_getparam),
	UAPI_IOCTL(FAKEGC_NR_GEM_CREATE, struct fakegc_gem_create, uapi_gem_create),
	UAPI_IOCTL(FAKEGC_NR_GEM_MMAP_OFFSET, struct fakegc_gem_map, uapi_gem_mmap_offset),
	UAPI_IOCTL(FAKEGC_NR_EVENT, struct fakegc_event_args, uapi_event),
	UAPI_IOCTL(FAKEGC_NR_FENCE, struct fakegc_fence_args, uapi_fence),
	UAPI_IOCTL(FAKEGC_NR_WAIT, struct fakegc_wait_args, uapi_wait),
};
const unsigned int fakegc_uapi_ioctl_count = sizeof(fakegc_uapi_ioctls) / sizeof(fakegc_uapi_ioctls[0]);
