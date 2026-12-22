// SPDX-License-Identifier: GPL-2.0-only
/*
 * Drives the registered drm_device the way two programs would: open(), ioctl() and close() through the driver's file_operations,
 * so the Linux paths for files, authentication, handles, names (flink), PRIME and sync objects run on the shim. Only opening is
 * done by hand; Linux finds the inode in devtmpfs.
 */
#include <linux/anon_inodes.h>
#include <linux/dma-buf.h>
#include <linux/file.h>
#include <linux/fs.h>
#include <linux/string.h>
#include <drm/drm_auth.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem.h>
#include <drm/drm_ioctl.h>
#include <uapi/drm/drm.h>
#include <uapi/drm/drm_mode.h>
#include <osum/drmgem.h>
#include "../../shim/src/lkpi.h"
#include "fakegc.h"

#define BO_WIDTH 64U
#define BO_HEIGHT 64U
#define BO_BPP 32U
#define BO_BYTES 16384ULL
#define UNKNOWN_HANDLE 999U
#define NAME_CAPACITY 16

struct buffer {
	u32 handle;
	u32 name;
	int fd;
};

void fakegc_check(bool passed, const char *name)
{
	_printk("lkpi: drmcheck %s %s\n", name, passed ? "ok" : "FAIL");
}

static long user_ioctl(struct file *file, unsigned int cmd, void *arg)
{
	return file->f_op->unlocked_ioctl(file, cmd, (unsigned long)arg);
}

static struct file *user_open(struct drm_minor *minor)
{
	struct file *file = anon_inode_getfile("card", minor->dev->driver->fops, NULL, O_RDWR);
	int rc;

	if (IS_ERR(file))
		return file;
	file->f_inode->i_rdev = MKDEV(DRM_MAJOR, minor->index);
	rc = file->f_op->open(file->f_inode, file);
	if (!rc)
		return file;
	/* Never opened: release() must not run. */
	file->f_op = NULL;
	fput(file);
	return ERR_PTR(rc);
}

/* The object behind a handle, without keeping a reference: only for comparing. */
static struct drm_gem_object *object_of(struct file *file, u32 handle)
{
	struct drm_gem_object *obj = drm_gem_object_lookup(file->private_data, handle);

	if (obj)
		drm_gem_object_put(obj);
	return obj;
}

static long close_handle(struct file *file, u32 handle)
{
	struct drm_gem_close args = { .handle = handle };

	return user_ioctl(file, DRM_IOCTL_GEM_CLOSE, &args);
}

static long open_name(struct file *file, u32 name, u32 *handle, u64 *size)
{
	struct drm_gem_open args = { .name = name };
	long rc = user_ioctl(file, DRM_IOCTL_GEM_OPEN, &args);

	*handle = args.handle;
	*size = args.size;
	return rc;
}

static long import_fd(struct file *file, int fd, u32 *handle)
{
	struct drm_prime_handle args = { .fd = fd };
	long rc = user_ioctl(file, DRM_IOCTL_PRIME_FD_TO_HANDLE, &args);

	*handle = args.handle;
	return rc;
}

static long export_fd(struct file *file, u32 handle, int *fd)
{
	struct drm_prime_handle args = { .handle = handle, .flags = DRM_CLOEXEC | DRM_RDWR, .fd = -1 };
	long rc = user_ioctl(file, DRM_IOCTL_PRIME_HANDLE_TO_FD, &args);

	*fd = args.fd;
	return rc;
}

static void check_files(struct file *a, struct file *b)
{
	char name[NAME_CAPACITY] = "";
	struct drm_version version = { .name = name, .name_len = sizeof(name) - 1 };
	struct drm_auth auth = { 0 };

	fakegc_check(!user_ioctl(a, DRM_IOCTL_VERSION, &version) && !strcmp(name, "fakegc") && version.version_major == 1, "version");
	fakegc_check(drm_is_current_master(a->private_data) && !drm_is_current_master(b->private_data), "first_open_is_master");
	fakegc_check(!user_ioctl(b, DRM_IOCTL_GET_MAGIC, &auth) && auth.magic && user_ioctl(b, DRM_IOCTL_AUTH_MAGIC, &auth) == -EACCES,
		     "only_master_authenticates");
	fakegc_check(!user_ioctl(a, DRM_IOCTL_AUTH_MAGIC, &auth) && user_ioctl(a, DRM_IOCTL_AUTH_MAGIC, &auth) == -EINVAL,
		     "magic_is_used_once");
}

static void check_create(struct fakegc *gc, struct file *a, struct buffer *bo)
{
	struct drm_mode_create_dumb create = { .width = BO_WIDTH, .height = BO_HEIGHT, .bpp = BO_BPP };
	struct drm_mode_map_dumb map = { 0 };
	struct drm_gem_object *obj;
	u64 core_offset = 0;
	u32 before = gc->core.live;

	fakegc_check(!user_ioctl(a, DRM_IOCTL_MODE_CREATE_DUMB, &create) && create.handle == 1 && create.size == BO_BYTES, "create_dumb");
	fakegc_check(gc->core.live == before + 1, "object_is_one_core_buffer");
	bo->handle = create.handle;
	obj = object_of(a, bo->handle);
	fakegc_check(obj && obj->dev == &gc->drm && obj->size == BO_BYTES && obj->handle_count == 1 && kref_read(&obj->refcount) == 1,
		     "handle_holds_the_object");
	map.handle = bo->handle;
	fakegc_check(obj && !lkpi_gem_mmap_offset(lkpi_drm_gem_core(obj), &core_offset) && core_offset &&
		     !user_ioctl(a, DRM_IOCTL_MODE_MAP_DUMB, &map) && map.offset == core_offset, "map_offset_is_the_cores");
	fakegc_check(obj && kref_read(&obj->refcount) == 1, "map_keeps_no_reference");
	map.handle = UNKNOWN_HANDLE;
	fakegc_check(user_ioctl(a, DRM_IOCTL_MODE_MAP_DUMB, &map) == -ENOENT && close_handle(a, UNKNOWN_HANDLE) == -EINVAL, "unknown_handle_refused");
}

static void check_flink(struct file *a, struct file *b, struct buffer *bo, u32 *b_handle)
{
	struct drm_gem_flink flink = { .handle = bo->handle };
	struct drm_gem_flink again = { .handle = bo->handle };
	u64 size = 0;

	fakegc_check(!user_ioctl(a, DRM_IOCTL_GEM_FLINK, &flink) && flink.name, "flink");
	fakegc_check(!user_ioctl(a, DRM_IOCTL_GEM_FLINK, &again) && again.name == flink.name, "flink_name_is_stable");
	bo->name = flink.name;
	fakegc_check(!open_name(b, bo->name, b_handle, &size) && size == BO_BYTES && object_of(b, *b_handle) == object_of(a, bo->handle),
		     "flink_open_finds_the_object");
	flink.handle = UNKNOWN_HANDLE;
	fakegc_check(user_ioctl(a, DRM_IOCTL_GEM_FLINK, &flink) == -ENOENT, "flink_unknown_handle_refused");
}

static void check_prime(struct fakegc *gc, struct file *a, struct file *b, struct buffer *bo, u32 *b_handle)
{
	struct dma_buf *first, *second;
	u32 before = gc->core.live, again = 0, own = 0;
	int fd = -1;

	fakegc_check(!export_fd(a, bo->handle, &bo->fd) && bo->fd >= 0 && !export_fd(a, bo->handle, &fd) && fd != bo->fd, "prime_export");
	first = dma_buf_get(bo->fd);
	second = dma_buf_get(fd);
	fakegc_check(!IS_ERR(first) && first == second && first->size == BO_BYTES, "prime_one_dma_buf_per_object");
	dma_buf_put(second);
	dma_buf_put(first);
	fakegc_check(!close_fd(fd), "prime_close_second_fd");
	fakegc_check(!import_fd(b, bo->fd, b_handle) && object_of(b, *b_handle) == object_of(a, bo->handle), "prime_import_finds_the_object");
	fakegc_check(!import_fd(b, bo->fd, &again) && again == *b_handle, "prime_import_twice_same_handle");
	fakegc_check(!import_fd(a, bo->fd, &own) && own == bo->handle, "prime_self_import_same_handle");
	fakegc_check(gc->core.live == before, "prime_makes_no_core_buffer");
	fakegc_check(import_fd(b, -1, &again) == -EBADF && export_fd(a, UNKNOWN_HANDLE, &fd) == -ENOENT, "prime_bad_arguments_refused");
}

/* The last handle takes the name with it, the dma-buf keeps the object, the last reference frees the core buffer. */
static void check_lifetime(struct fakegc *gc, struct file *a, struct file *b, struct buffer *bo, u32 flinked, u32 imported)
{
	u32 live = gc->core.live, handle = 0;
	u64 size;

	fakegc_check(!close_handle(a, bo->handle) && !object_of(a, bo->handle) && object_of(b, imported), "other_file_keeps_the_object");
	fakegc_check(!close_handle(b, flinked) && !close_handle(b, imported) && open_name(b, bo->name, &handle, &size) == -ENOENT,
		     "last_handle_drops_the_name");
	fakegc_check(gc->core.live == live && !import_fd(a, bo->fd, &handle) && object_of(a, handle), "dma_buf_keeps_the_object");
	fakegc_check(!close_handle(a, handle) && gc->core.live == live && !close_fd(bo->fd) && gc->core.live == live - 1,
		     "last_reference_frees_the_core_buffer");
}

static void check_syncobj(struct file *a, struct file *b)
{
	struct drm_syncobj_create create = { .flags = DRM_SYNCOBJ_CREATE_SIGNALED };
	struct drm_syncobj_handle share = { .fd = -1 }, import = { 0 };
	struct drm_syncobj_array array = { .count_handles = 1 };
	struct drm_syncobj_wait wait = { .count_handles = 1 };
	struct drm_syncobj_destroy destroy = { 0 };

	fakegc_check(!user_ioctl(a, DRM_IOCTL_SYNCOBJ_CREATE, &create) && create.handle, "syncobj_create");
	wait.handles = array.handles = (u64)(unsigned long)&create.handle;
	fakegc_check(!user_ioctl(a, DRM_IOCTL_SYNCOBJ_WAIT, &wait), "syncobj_signaled_wait_returns");
	share.handle = create.handle;
	fakegc_check(!user_ioctl(a, DRM_IOCTL_SYNCOBJ_HANDLE_TO_FD, &share) && share.fd >= 0, "syncobj_export");
	import.fd = share.fd;
	fakegc_check(!user_ioctl(b, DRM_IOCTL_SYNCOBJ_FD_TO_HANDLE, &import) && import.handle, "syncobj_import");
	fakegc_check(!user_ioctl(a, DRM_IOCTL_SYNCOBJ_RESET, &array), "syncobj_reset");
	wait.handles = (u64)(unsigned long)&import.handle;
	fakegc_check(user_ioctl(b, DRM_IOCTL_SYNCOBJ_WAIT, &wait) == -EINVAL, "syncobj_reset_seen_by_importer");
	destroy.handle = create.handle;
	fakegc_check(!close_fd(share.fd) && !user_ioctl(a, DRM_IOCTL_SYNCOBJ_DESTROY, &destroy) &&
		     user_ioctl(a, DRM_IOCTL_SYNCOBJ_DESTROY, &destroy) == -EINVAL, "syncobj_destroy");
}

void fakegc_drm_check(struct fakegc *gc)
{
	struct drm_mode_create_dumb left = { .width = BO_WIDTH, .height = BO_HEIGHT, .bpp = BO_BPP };
	struct file *a = user_open(gc->drm.primary), *b = user_open(gc->drm.primary);
	struct buffer bo = { .fd = -1 };
	u32 flinked = 0, imported = 0, before = gc->core.live;

	fakegc_check(!IS_ERR(a) && !IS_ERR(b) && atomic_read(&gc->drm.open_count) == 2, "open_twice");
	if (IS_ERR(a) || IS_ERR(b))
		return;
	check_files(a, b);
	check_create(gc, a, &bo);
	check_flink(a, b, &bo, &flinked);
	check_prime(gc, a, b, &bo, &imported);
	check_lifetime(gc, a, b, &bo, flinked, imported);
	check_syncobj(a, b);
	(void)user_ioctl(b, DRM_IOCTL_MODE_CREATE_DUMB, &left);
	fput(b);
	fakegc_check(left.handle && gc->core.live == before, "close_frees_forgotten_handles");
	fput(a);
	fakegc_check(!atomic_read(&gc->drm.open_count) && !gc->drm.master, "last_close_drops_master");
}
