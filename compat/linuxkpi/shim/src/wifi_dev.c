#include "wifi.h"
#include <linux/dmi.h>
#include <linux/devcoredump.h>
#include <linux/vmalloc.h>

static bool driver_released;

void device_release_driver(struct device *dev)
{
	(void)dev;
	driver_released = true;
}

bool lkpi_driver_released(void)
{
	return driver_released;
}

int device_reprobe(struct device *dev)
{
	(void)dev;
	return 0;
}

const char *dmi_get_system_info(int field)
{
	(void)field;
	return NULL;
}

int dmi_check_system(const struct dmi_system_id *list)
{
	(void)list;
	return 0;
}

const struct dmi_system_id *dmi_first_match(const struct dmi_system_id *list)
{
	(void)list;
	return NULL;
}

void dev_coredumpv(struct device *dev, void *data, size_t datalen, gfp_t gfp)
{
	(void)dev;
	(void)datalen;
	(void)gfp;
	vfree(data);
}
