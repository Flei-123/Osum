// SPDX-License-Identifier: GPL-2.0-only
// DRM mode-object IDR registry and property storage (drivers/gpu/drm/drm_mode_object.c equivalent on drmrt).
#include <drm/drm_crtc.h>
#include <drm/drm_device.h>
#include <drm/drm_file.h>
#include <drm/drm_mode_config.h>
#include <drm/drm_mode_object.h>
#include <drm/drm_property.h>
#include <linux/idr.h>
#include <linux/slab.h>
#include <linux/uaccess.h>

int __drm_mode_object_add(struct drm_device *dev, struct drm_mode_object *obj,
			  uint32_t obj_type, bool register_obj,
			  void (*obj_free_cb)(struct kref *kref))
{
	int ret;

	if (!dev || !obj)
		return -EINVAL;
	ret = idr_alloc(&dev->mode_config.object_idr, register_obj ? obj : NULL, 1, 0, GFP_KERNEL);
	if (ret < 0)
		return ret;
	obj->id = (uint32_t)ret;
	obj->type = obj_type;
	obj->free_cb = obj_free_cb;
	if (obj_free_cb)
		kref_init(&obj->refcount);
	return 0;
}

int drm_mode_object_add(struct drm_device *dev, struct drm_mode_object *obj, uint32_t obj_type)
{
	return __drm_mode_object_add(dev, obj, obj_type, true, NULL);
}

void drm_mode_object_register(struct drm_device *dev, struct drm_mode_object *obj)
{
	if (!dev || !obj || !obj->id)
		return;
	idr_replace(&dev->mode_config.object_idr, obj, obj->id);
}

void drm_mode_object_unregister(struct drm_device *dev, struct drm_mode_object *object)
{
	if (!dev || !object || !object->id)
		return;
	idr_remove(&dev->mode_config.object_idr, object->id);
	object->id = 0;
}

void drm_mode_object_get(struct drm_mode_object *obj)
{
	if (obj && obj->free_cb)
		kref_get(&obj->refcount);
}

void drm_mode_object_put(struct drm_mode_object *obj)
{
	if (obj && obj->free_cb)
		kref_put(&obj->refcount, obj->free_cb);
}

struct drm_mode_object *__drm_mode_object_find(struct drm_device *dev, struct drm_file *file_priv,
					       uint32_t id, uint32_t type)
{
	struct drm_mode_object *obj;

	(void)file_priv;
	if (!dev)
		return NULL;
	obj = idr_find(&dev->mode_config.object_idr, id);
	if (!obj)
		return NULL;
	if (type != DRM_MODE_OBJECT_ANY && obj->type != type)
		return NULL;
	if (obj->free_cb)
		drm_mode_object_get(obj);
	return obj;
}

struct drm_mode_object *drm_mode_object_find(struct drm_device *dev, struct drm_file *file_priv,
					     uint32_t id, uint32_t type)
{
	return __drm_mode_object_find(dev, file_priv, id, type);
}

void drm_object_attach_property(struct drm_mode_object *obj, struct drm_property *property, uint64_t init_val)
{
	struct drm_object_properties *props;
	int count;

	if (!obj || !obj->properties || !property)
		return;
	props = obj->properties;
	count = props->count;
	if (count >= DRM_OBJECT_MAX_PROPERTY)
		return;
	props->properties[count] = property;
	props->values[count] = init_val;
	props->count = count + 1;
}

int drm_object_property_set_value(struct drm_mode_object *obj, struct drm_property *property, uint64_t val)
{
	struct drm_object_properties *props;
	int i;

	if (!obj || !obj->properties || !property)
		return -EINVAL;
	props = obj->properties;
	for (i = 0; i < props->count; i++) {
		if (props->properties[i] == property) {
			props->values[i] = val;
			return 0;
		}
	}
	return -EINVAL;
}

int drm_object_property_get_default_value(struct drm_mode_object *obj, struct drm_property *property, uint64_t *val)
{
	struct drm_object_properties *props;
	int i;

	if (!obj || !obj->properties || !property || !val)
		return -EINVAL;
	props = obj->properties;
	for (i = 0; i < props->count; i++) {
		if (props->properties[i] == property) {
			*val = props->values[i];
			return 0;
		}
	}
	return -EINVAL;
}

struct drm_property *drm_mode_obj_find_prop_id(struct drm_mode_object *obj, uint32_t prop_id)
{
	struct drm_object_properties *props;
	int i;

	if (!obj || !obj->properties)
		return NULL;
	props = obj->properties;
	for (i = 0; i < props->count; i++) {
		if (props->properties[i] && props->properties[i]->base.id == prop_id)
			return props->properties[i];
	}
	return NULL;
}

int drm_mode_object_get_properties(struct drm_mode_object *obj, bool atomic,
				   uint32_t __user *prop_ptr, uint64_t __user *prop_values,
				   uint32_t *arg_count_props)
{
	struct drm_object_properties *props;
	uint32_t count = 0;
	int i;

	(void)atomic;
	if (!obj || !obj->properties || !arg_count_props)
		return -EINVAL;
	props = obj->properties;
	for (i = 0; i < props->count; i++) {
		struct drm_property *p = props->properties[i];

		if (!p)
			continue;
		if (count < *arg_count_props) {
			if (prop_ptr && copy_to_user(prop_ptr + count, &p->base.id, sizeof(uint32_t)))
				return -EFAULT;
			if (prop_values && copy_to_user(prop_values + count, &props->values[i], sizeof(uint64_t)))
				return -EFAULT;
		}
		count++;
	}
	*arg_count_props = count;
	return 0;
}

int drm_mode_obj_set_property_ioctl(struct drm_device *dev, void *data, struct drm_file *file_priv)
{
	struct drm_mode_obj_set_property *arg = data;
	struct drm_mode_object *obj;
	struct drm_property *prop;
	int ret;

	if (!dev || !arg)
		return -EINVAL;
	obj = drm_mode_object_find(dev, file_priv, arg->obj_id, arg->obj_type);
	if (!obj)
		return -ENOENT;
	prop = drm_mode_obj_find_prop_id(obj, arg->prop_id);
	ret = prop ? drm_object_property_set_value(obj, prop, arg->value) : -EINVAL;
	drm_mode_object_put(obj);
	return ret;
}

void drm_mode_config_cleanup(struct drm_device *dev)
{
	if (!dev)
		return;
	idr_destroy(&dev->mode_config.object_idr);
	idr_destroy(&dev->mode_config.tile_idr);
}
