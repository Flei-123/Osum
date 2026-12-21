// SPDX-License-Identifier: GPL-2.0-only
// Device model of the shared runtime: names, driver data, references and the devres list. There is no driver core,
// so references are not counted: a device lives as long as the module that owns it.
#include "lkpi_common.h"
#include <linux/device.h>
#include <linux/slab.h>

#define LKPI_FORMAT_MAX 256
#define DEV_PRINTK_LINE 256

struct devres {
	struct devres *next;
	struct device *dev;
	void (*release)(void *payload);
} __attribute__((aligned(16)));

static struct devres *devres_head;

const char *dev_name(const struct device *dev)
{
	if (dev->init_name)
		return dev->init_name;
	return dev->kobj.name ? dev->kobj.name : "";
}

void *dev_get_drvdata(const struct device *dev)
{
	return dev->driver_data;
}

void dev_set_drvdata(struct device *dev, void *data)
{
	dev->driver_data = data;
}

struct device *get_device(struct device *dev)
{
	return dev;
}

void put_device(struct device *dev)
{
	(void)dev;
}

const char *dev_driver_string(const struct device *dev)
{
	if (dev->driver && dev->driver->name)
		return dev->driver->name;
	return dev_name(dev);
}

void *lkpi_devres_alloc(struct device *dev, size_t size, void (*release)(void *payload))
{
	struct devres *res = kzalloc(sizeof(*res) + size, GFP_KERNEL);

	if (!res)
		return NULL;
	res->dev = dev;
	res->release = release;
	res->next = devres_head;
	devres_head = res;
	return res + 1;
}

void lkpi_devres_release(struct device *dev)
{
	struct devres **link = &devres_head;
	struct devres *res;

	while ((res = *link)) {
		if (dev && res->dev != dev) {
			link = &res->next;
			continue;
		}
		*link = res->next;
		if (res->release)
			res->release(res + 1);
		kfree(res);
	}
}

void *devm_kzalloc(struct device *dev, size_t size, gfp_t gfp)
{
	(void)gfp;
	return lkpi_devres_alloc(dev, size, NULL);
}

char *devm_kasprintf(struct device *dev, gfp_t gfp, const char *fmt, ...)
{
	char text[LKPI_FORMAT_MAX];
	va_list args;
	char *copy;
	int len;

	va_start(args, fmt);
	len = vsnprintf(text, sizeof(text), fmt, args);
	va_end(args);
	if (len < 0 || (size_t)len >= sizeof(text))
		return NULL;
	copy = devm_kzalloc(dev, len + 1, gfp);
	if (copy)
		memcpy(copy, text, len + 1);
	return copy;
}


/* A deferred probe is routine, anything else is an error: the message is only printed for the latter. Returns err. */
int dev_err_probe(const struct device *dev, int err, const char *fmt, ...)
{
	char line[DEV_PRINTK_LINE];
	va_list args;

	if (err == -EPROBE_DEFER)
		return err;
	va_start(args, fmt);
	vsnprintf(line, sizeof(line), fmt, args);
	va_end(args);
	dev_printk(KERN_ERR, dev, "error %d: %s", err, line);
	return err;
}

void dev_printk(const char *level, const struct device *dev, const char *fmt, ...)
{
	char line[DEV_PRINTK_LINE];
	va_list args;

	(void)level;
	(void)dev;
	va_start(args, fmt);
	vsnprintf(line, sizeof(line), fmt, args);
	va_end(args);
	_printk("lkpi: %s", line);
}
