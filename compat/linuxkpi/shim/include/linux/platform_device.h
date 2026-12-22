/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PLATFORM_DEVICE_H
#define LKPI_LINUX_PLATFORM_DEVICE_H
#include <linux/device.h>
#include <linux/io.h>
/* Platform devices exist for DRM helpers that register a child device; the PCI GPUs never use them. */
struct platform_device { const char *name; int id; struct device dev; u32 num_resources; struct resource *resource; };
struct platform_driver { int (*probe)(struct platform_device *); void (*remove)(struct platform_device *); struct device_driver driver; };
extern const struct bus_type platform_bus_type;
#define to_platform_device(x) container_of((x), struct platform_device, dev)
#define dev_is_platform(dev) ((dev)->bus == &platform_bus_type)
#define platform_get_drvdata(pdev) dev_get_drvdata(&(pdev)->dev)
#define platform_set_drvdata(pdev, data) dev_set_drvdata(&(pdev)->dev, (data))
struct platform_device *platform_device_register_simple(const char *name, int id, const struct resource *res, unsigned int num);
void platform_device_unregister(struct platform_device *pdev);
int platform_driver_register(struct platform_driver *drv);
void platform_driver_unregister(struct platform_driver *drv);
struct resource *platform_get_resource(struct platform_device *pdev, unsigned int type, unsigned int num);
int platform_get_irq(struct platform_device *pdev, unsigned int num);
struct fwnode_handle;
struct property_entry;
struct platform_device_info {
	struct device *parent;
	struct fwnode_handle *fwnode;
	bool of_node_reused;
	const char *name;
	int id;
	const struct resource *res;
	unsigned int num_res;
	const void *data;
	size_t size_data;
	u64 dma_mask;
	const struct property_entry *properties;
};
struct platform_device *platform_device_register_full(const struct platform_device_info *pdevinfo);
#endif
