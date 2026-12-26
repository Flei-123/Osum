// SPDX-License-Identifier: GPL-2.0-only
// Linux driver-model runtime for DRM drivers: device/child registry, classes, bus notifiers, drivers, device links,
// components, platform/auxiliary devices, char-dev majors, uevent formatting and CONFIG_RELAY=n fallbacks.
#include <linux/auxiliary_bus.h>
#include <linux/component.h>
#include <linux/device.h>
#include <linux/fs.h>
#include <linux/notifier.h>
#include <linux/platform_device.h>
#include <linux/relay.h>
#include <linux/slab.h>
#include <linux/string.h>

#define DEV_REG_MAX 64
#define LINK_REG_MAX 64
#define COMP_REG_MAX 32
#define CHRDEV_MAX 32

struct dev_entry {
	struct device *dev;
	bool used;
	bool owned;
};

struct device_link {
	struct device *consumer;
	struct device *supplier;
	u32 flags;
	bool used;
};

struct comp_entry {
	struct device *dev;
	const struct component_ops *ops;
	int subcomponent;
	bool used;
};

struct chrdev_entry {
	unsigned int major;
	const char *name;
	const struct file_operations *fops;
	bool used;
};

static struct dev_entry dev_reg[DEV_REG_MAX];
static struct device_link link_reg[LINK_REG_MAX];
static struct comp_entry comp_reg[COMP_REG_MAX];
static struct chrdev_entry chrdev_reg[CHRDEV_MAX];
static BLOCKING_NOTIFIER_HEAD(bus_notifier_head);

void device_initialize(struct device *dev)
{
	if (!dev)
		return;
	kref_init(&dev->kobj.kref);
	dev->kobj.state_initialized = 1;
}

int device_add(struct device *dev)
{
	unsigned int i;

	if (!dev)
		return -EINVAL;
	if (dev->init_name) {
		/* The kobject owns its name and frees it, so a literal has to be copied. */
		if (dev_set_name(dev, "%s", dev->init_name))
			return -ENOMEM;
		dev->init_name = NULL;
	}
	for (i = 0; i < DEV_REG_MAX; i++) {
		if (!dev_reg[i].used) {
			dev_reg[i].dev = dev;
			dev_reg[i].used = true;
			dev_reg[i].owned = false;
			dev->kobj.state_in_sysfs = 1;
			return 0;
		}
	}
	return -ENOSPC;
}

void device_del(struct device *dev)
{
	unsigned int i;

	if (!dev)
		return;
	dev->kobj.state_in_sysfs = 0;
	for (i = 0; i < DEV_REG_MAX; i++) {
		if (dev_reg[i].used && dev_reg[i].dev == dev)
			dev_reg[i].used = false;
	}
}

int device_register(struct device *dev)
{
	device_initialize(dev);
	return device_add(dev);
}

void device_unregister(struct device *dev)
{
	if (!dev)
		return;
	device_del(dev);
	put_device(dev);
}

struct device *device_create(const struct class *cls, struct device *parent, dev_t devt, void *drvdata, const char *fmt, ...)
{
	struct device *dev = kzalloc(sizeof(*dev), GFP_KERNEL);
	unsigned int i;
	int rc;

	(void)fmt;
	if (!dev)
		return ERR_PTR(-ENOMEM);
	dev->class = cls;
	dev->parent = parent;
	dev->devt = devt;
	dev->driver_data = drvdata;
	rc = device_register(dev);
	if (rc) {
		kfree(dev);
		return ERR_PTR(rc);
	}
	for (i = 0; i < DEV_REG_MAX; i++) {
		if (dev_reg[i].used && dev_reg[i].dev == dev)
			dev_reg[i].owned = true;
	}
	return dev;
}

void device_destroy(const struct class *cls, dev_t devt)
{
	unsigned int i;

	for (i = 0; i < DEV_REG_MAX; i++) {
		struct device *dev = dev_reg[i].dev;

		if (!dev_reg[i].used || !dev || dev->class != cls || dev->devt != devt)
			continue;
		dev_reg[i].used = false;
		if (dev_reg[i].owned)
			kfree(dev);
		return;
	}
}

int device_for_each_child(struct device *parent, void *data, int (*fn)(struct device *dev, void *data))
{
	unsigned int i;

	if (!fn)
		return 0;
	for (i = 0; i < DEV_REG_MAX; i++) {
		int rc;

		if (!dev_reg[i].used || dev_reg[i].dev->parent != parent)
			continue;
		rc = fn(dev_reg[i].dev, data);
		if (rc)
			return rc;
	}
	return 0;
}

int device_for_each_child_reverse(struct device *parent, void *data, int (*fn)(struct device *dev, void *data))
{
	int i;

	if (!fn)
		return 0;
	for (i = DEV_REG_MAX - 1; i >= 0; i--) {
		int rc;

		if (!dev_reg[i].used || dev_reg[i].dev->parent != parent)
			continue;
		rc = fn(dev_reg[i].dev, data);
		if (rc)
			return rc;
	}
	return 0;
}

struct class *class_create(const char *name)
{
	struct class *cls = kzalloc(sizeof(*cls), GFP_KERNEL);

	if (!cls)
		return ERR_PTR(-ENOMEM);
	cls->name = name;
	return cls;
}

void class_destroy(const struct class *cls)
{
	if (cls && !IS_ERR(cls))
		kfree(cls);
}

const struct bus_type platform_bus_type = { .name = "platform" };

/* PCI devices are probed by the driver module itself, so a bus only has to exist as an identity for its child devices. */
int bus_register(const struct bus_type *bus)
{
	return bus && bus->name ? 0 : -EINVAL;
}

void bus_unregister(const struct bus_type *bus)
{
	(void)bus;
}

int bus_register_notifier(const struct bus_type *bus, struct notifier_block *nb)
{
	(void)bus;
	return blocking_notifier_chain_register(&bus_notifier_head, nb);
}

int bus_unregister_notifier(const struct bus_type *bus, struct notifier_block *nb)
{
	(void)bus;
	return blocking_notifier_chain_unregister(&bus_notifier_head, nb);
}

int driver_register(struct device_driver *drv)
{
	return drv ? 0 : -EINVAL;
}

void driver_unregister(struct device_driver *drv)
{
	(void)drv;
}

struct device_link *device_link_add(struct device *consumer, struct device *supplier, u32 flags)
{
	unsigned int i;

	for (i = 0; i < LINK_REG_MAX; i++) {
		if (link_reg[i].used)
			continue;
		link_reg[i].consumer = consumer;
		link_reg[i].supplier = supplier;
		link_reg[i].flags = flags;
		link_reg[i].used = true;
		return &link_reg[i];
	}
	return NULL;
}

void device_link_del(struct device_link *link)
{
	if (link)
		link->used = false;
}

void device_link_remove(void *consumer, struct device *supplier)
{
	unsigned int i;

	for (i = 0; i < LINK_REG_MAX; i++) {
		if (link_reg[i].used && link_reg[i].consumer == consumer && link_reg[i].supplier == supplier)
			link_reg[i].used = false;
	}
}

int component_add_typed(struct device *dev, const struct component_ops *ops, int subcomponent)
{
	unsigned int i;

	for (i = 0; i < COMP_REG_MAX; i++) {
		if (comp_reg[i].used)
			continue;
		comp_reg[i].dev = dev;
		comp_reg[i].ops = ops;
		comp_reg[i].subcomponent = subcomponent;
		comp_reg[i].used = true;
		return 0;
	}
	return -ENOSPC;
}

void component_del(struct device *dev, const struct component_ops *ops)
{
	unsigned int i;

	for (i = 0; i < COMP_REG_MAX; i++) {
		if (comp_reg[i].used && comp_reg[i].dev == dev && comp_reg[i].ops == ops)
			comp_reg[i].used = false;
	}
}

struct platform_device *platform_device_register_full(const struct platform_device_info *pdevinfo)
{
	struct platform_device *pdev;
	int rc;

	if (!pdevinfo)
		return ERR_PTR(-EINVAL);
	pdev = kzalloc(sizeof(*pdev), GFP_KERNEL);
	if (!pdev)
		return ERR_PTR(-ENOMEM);
	pdev->name = pdevinfo->name;
	pdev->id = pdevinfo->id;
	pdev->dev.parent = pdevinfo->parent;
	pdev->dev.fwnode = pdevinfo->fwnode;
	if (pdevinfo->data && pdevinfo->size_data) {
		pdev->dev.platform_data = kmemdup(pdevinfo->data, pdevinfo->size_data, GFP_KERNEL);
		if (!pdev->dev.platform_data) {
			kfree(pdev);
			return ERR_PTR(-ENOMEM);
		}
	}
	rc = device_register(&pdev->dev);
	if (rc) {
		kfree(pdev->dev.platform_data);
		kfree(pdev);
		return ERR_PTR(rc);
	}
	return pdev;
}

void platform_device_unregister(struct platform_device *pdev)
{
	if (!pdev || IS_ERR(pdev))
		return;
	device_unregister(&pdev->dev);
	kfree(pdev->dev.platform_data);
	kfree(pdev);
}

int auxiliary_device_init(struct auxiliary_device *auxdev)
{
	if (!auxdev || !auxdev->dev.parent || !auxdev->name)
		return -EINVAL;
	device_initialize(&auxdev->dev);
	return 0;
}

int __auxiliary_device_add(struct auxiliary_device *auxdev, const char *modname)
{
	(void)modname;
	if (!auxdev)
		return -EINVAL;
	return device_add(&auxdev->dev);
}

int dev_pm_domain_attach(struct device *dev, bool power_on)
{
	(void)dev;
	(void)power_on;
	return 0;
}

void dev_pm_domain_detach(struct device *dev, bool power_off)
{
	(void)dev;
	(void)power_off;
}

int add_uevent_var(struct kobj_uevent_env *env, const char *format, ...)
{
	(void)env;
	(void)format;
	return 0;
}

int register_chrdev(unsigned int major, const char *name, const struct file_operations *fops)
{
	unsigned int i;
	unsigned int chosen = major ? major : 240;

	for (i = 0; i < CHRDEV_MAX; i++) {
		if (!chrdev_reg[i].used) {
			if (!major)
				chosen = 240 + i;
			chrdev_reg[i].major = chosen;
			chrdev_reg[i].name = name;
			chrdev_reg[i].fops = fops;
			chrdev_reg[i].used = true;
			return major ? 0 : (int)chosen;
		}
	}
	return -EBUSY;
}

void unregister_chrdev(unsigned int major, const char *name)
{
	unsigned int i;

	(void)name;
	for (i = 0; i < CHRDEV_MAX; i++) {
		if (chrdev_reg[i].used && chrdev_reg[i].major == major)
			chrdev_reg[i].used = false;
	}
}

/* CONFIG_RELAY=n: GuC debugfs relay is absent; relay_open returns NULL cleanly. */
struct rchan *relay_open(const char *base_filename, struct dentry *parent, size_t subbuf_size,
			 size_t n_subbufs, const struct rchan_callbacks *cb, void *private_data)
{
	(void)base_filename; (void)parent; (void)subbuf_size; (void)n_subbufs; (void)cb; (void)private_data;
	return NULL;
}

void relay_close(struct rchan *chan)
{
	(void)chan;
}

void relay_flush(struct rchan *chan)
{
	(void)chan;
}

int relay_buf_full(struct rchan_buf *buf)
{
	(void)buf;
	return 0;
}

size_t relay_switch_subbuf(struct rchan_buf *buf, size_t length)
{
	(void)buf;
	(void)length;
	return 0;
}
