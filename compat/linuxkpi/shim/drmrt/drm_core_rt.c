// SPDX-License-Identifier: GPL-2.0-only
// DRM device allocation, file/ioctl/event/lease/client/sysfs and GEM PRIME/vmap runtime (drmrt core glue).
#include <linux/fs.h>
#include <drm/drm_auth.h>
#include <drm/drm_client.h>
#include <drm/drm_connector.h>
#include <drm/drm_device.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem.h>
#include <drm/drm_ioctl.h>
#include <drm/drm_lease.h>
#include <drm/drm_prime.h>
#include <drm/drm_print.h>
#include <drm/drm_sysfs.h>
#include <drm/drm_vma_manager.h>
#include <linux/dma-buf.h>
#include <linux/idr.h>
#include <linux/iosys-map.h>
#include <linux/slab.h>
#include <linux/uaccess.h>

struct class *drm_class;

void drm_dev_get(struct drm_device *dev)
{
	if (dev)
		kref_get(&dev->ref);
}

void *__devm_drm_dev_alloc(struct device *parent, const struct drm_driver *driver,
			   size_t size, size_t offset)
{
	void *container;
	struct drm_device *dev;

	if (!driver || size < offset + sizeof(*dev))
		return ERR_PTR(-EINVAL);
	container = kzalloc(size, GFP_KERNEL);
	if (!container)
		return ERR_PTR(-ENOMEM);
	dev = (struct drm_device *)((u8 *)container + offset);
	kref_init(&dev->ref);
	dev->dev = parent;
	dev->driver = driver;
	spin_lock_init(&dev->event_lock);
	mutex_init(&dev->struct_mutex);
	mutex_init(&dev->master_mutex);
	mutex_init(&dev->filelist_mutex);
	mutex_init(&dev->clientlist_mutex);
	mutex_init(&dev->mode_config.mutex);
	mutex_init(&dev->mode_config.idr_mutex);
	mutex_init(&dev->mode_config.fb_lock);
	mutex_init(&dev->mode_config.blob_lock);
	INIT_LIST_HEAD(&dev->filelist);
	INIT_LIST_HEAD(&dev->filelist_internal);
	INIT_LIST_HEAD(&dev->clientlist);
	INIT_LIST_HEAD(&dev->vblank_event_list);
	INIT_LIST_HEAD(&dev->managed.resources);
	INIT_LIST_HEAD(&dev->mode_config.fb_list);
	INIT_LIST_HEAD(&dev->mode_config.crtc_list);
	INIT_LIST_HEAD(&dev->mode_config.connector_list);
	INIT_LIST_HEAD(&dev->mode_config.encoder_list);
	INIT_LIST_HEAD(&dev->mode_config.property_list);
	INIT_LIST_HEAD(&dev->mode_config.property_blob_list);
	INIT_LIST_HEAD(&dev->mode_config.plane_list);
	INIT_LIST_HEAD(&dev->mode_config.privobj_list);
	idr_init(&dev->mode_config.object_idr);
	idr_init(&dev->mode_config.tile_idr);
	return container;
}

int drm_open(struct inode *inode, struct file *filp)
{
	(void)inode; (void)filp;
	return -ENODEV;
}

int drm_release_noglobal(struct inode *inode, struct file *filp)
{
	(void)inode; (void)filp;
	return 0;
}

ssize_t drm_read(struct file *filp, char __user *buffer, size_t count, loff_t *offset)
{
	(void)filp; (void)buffer; (void)count; (void)offset;
	return 0;
}

__poll_t drm_poll(struct file *filp, struct poll_table_struct *wait)
{
	(void)filp; (void)wait;
	return 0;
}

long drm_ioctl(struct file *filp, unsigned int cmd, unsigned long arg)
{
	(void)filp; (void)cmd; (void)arg;
	return -ENOTTY;
}

int drm_noop(struct drm_device *dev, void *data, struct drm_file *file_priv)
{
	(void)dev; (void)data; (void)file_priv;
	return 0;
}

int drm_invalid_op(struct drm_device *dev, void *data, struct drm_file *file_priv)
{
	(void)dev; (void)data; (void)file_priv;
	return -EINVAL;
}

int drm_event_reserve_init(struct drm_device *dev, struct drm_file *file_priv,
			   struct drm_pending_event *p, struct drm_event *e)
{
	(void)dev;
	if (!p || !e)
		return -EINVAL;
	p->file_priv = file_priv;
	p->event = e;
	INIT_LIST_HEAD(&p->link);
	INIT_LIST_HEAD(&p->pending_link);
	return 0;
}

void drm_event_cancel_free(struct drm_device *dev, struct drm_pending_event *p)
{
	(void)dev;
	if (!p)
		return;
	if (!list_empty(&p->link))
		list_del_init(&p->link);
	kfree(p);
}

bool drm_is_current_master(struct drm_file *fpriv)
{
	return fpriv != NULL;
}

bool drm_lease_held(struct drm_file *file_priv, int id)
{
	(void)file_priv; (void)id;
	return true;
}

uint32_t drm_lease_filter_crtcs(struct drm_file *file_priv, uint32_t crtcs)
{
	(void)file_priv;
	return crtcs;
}

void drm_client_dev_hotplug(struct drm_device *dev)
{
	(void)dev;
}

void drm_client_dev_unregister(struct drm_device *dev)
{
	(void)dev;
}

void drm_sysfs_hotplug_event(struct drm_device *dev)
{
	(void)dev;
}

void drm_sysfs_connector_hotplug_event(struct drm_connector *connector)
{
	(void)connector;
}

void drm_sysfs_connector_property_event(struct drm_connector *connector, struct drm_property *property)
{
	(void)connector; (void)property;
}

int drm_sysfs_connector_add(struct drm_connector *connector)
{
	(void)connector;
	return 0;
}

int drm_sysfs_connector_add_late(struct drm_connector *connector)
{
	(void)connector;
	return 0;
}

void drm_sysfs_connector_remove_early(struct drm_connector *connector)
{
	(void)connector;
}

void drm_sysfs_connector_remove(struct drm_connector *connector)
{
	(void)connector;
}

struct dma_buf *drm_gem_dmabuf_export(struct drm_device *dev, struct dma_buf_export_info *exp_info)
{
	struct dma_buf *dma_buf = dma_buf_export(exp_info);

	if (!IS_ERR(dma_buf) && dev)
		drm_dev_get(dev);
	return dma_buf;
}

void drm_gem_dmabuf_release(struct dma_buf *dma_buf)
{
	struct drm_gem_object *obj = dma_buf ? dma_buf->priv : NULL;

	if (obj)
		drm_gem_object_put(obj);
}

void drm_gem_unmap_dma_buf(struct dma_buf_attachment *attach, struct sg_table *sgt, enum dma_data_direction dir)
{
	(void)attach; (void)sgt; (void)dir;
}

int drm_gem_prime_mmap(struct drm_gem_object *obj, struct vm_area_struct *vma)
{
	(void)obj; (void)vma;
	return -EOPNOTSUPP;
}

void drm_prime_gem_destroy(struct drm_gem_object *obj, struct sg_table *sg)
{
	struct dma_buf_attachment *attach = obj ? obj->import_attach : NULL;
	struct dma_buf *dma_buf;

	if (!attach)
		return;
	if (sg)
		dma_buf_unmap_attachment(attach, sg, DMA_BIDIRECTIONAL);
	dma_buf = attach->dmabuf;
	dma_buf_detach(dma_buf, attach);
	dma_buf_put(dma_buf);
	obj->import_attach = NULL;
}

int drm_gem_vmap_unlocked(struct drm_gem_object *obj, struct iosys_map *map)
{
	if (!obj || !obj->funcs || !obj->funcs->vmap)
		return -EOPNOTSUPP;
	return obj->funcs->vmap(obj, map);
}

void drm_gem_vunmap_unlocked(struct drm_gem_object *obj, struct iosys_map *map)
{
	if (obj && obj->funcs && obj->funcs->vunmap)
		obj->funcs->vunmap(obj, map);
}

void drm_gem_print_info(struct drm_printer *p, unsigned int indent, const struct drm_gem_object *obj)
{
	if (!p || !obj)
		return;
	if (obj->funcs && obj->funcs->print_info)
		obj->funcs->print_info(p, indent, obj);
}
