// SPDX-License-Identifier: GPL-2.0-only
// ACPI device/resource queries and notifier chain for DRM drivers. Osum does not expose an AML device tree to
// linuxkpi modules, so device/resource lookups report absent (0 resources / AE_NOT_FOUND) and the notifier chain
// records subscribers on the shared blocking notifier list.
#include <linux/acpi.h>
#include <linux/i2c.h>
#include <linux/notifier.h>

static BLOCKING_NOTIFIER_HEAD(acpi_chain_head);

int register_acpi_notifier(struct notifier_block *nb)
{
	return blocking_notifier_chain_register(&acpi_chain_head, nb);
}

int unregister_acpi_notifier(struct notifier_block *nb)
{
	return blocking_notifier_chain_unregister(&acpi_chain_head, nb);
}

int acpi_dev_get_resources(struct acpi_device *adev, struct list_head *list,
			   int (*preproc)(struct acpi_resource *, void *), void *preproc_data)
{
	(void)adev; (void)preproc; (void)preproc_data;
	if (list)
		INIT_LIST_HEAD(list);
	return 0;
}

void acpi_dev_free_resource_list(struct list_head *list)
{
	if (list)
		INIT_LIST_HEAD(list);
}

acpi_handle acpi_device_handle(struct acpi_device *adev)
{
	(void)adev;
	return NULL;
}

struct acpi_device *acpi_find_child_device(struct acpi_device *parent, u64 address, bool check_children)
{
	(void)parent; (void)address; (void)check_children;
	return NULL;
}

struct fwnode_handle *acpi_fwnode_handle(struct acpi_device *adev)
{
	(void)adev;
	return NULL;
}

acpi_status acpi_get_handle(acpi_handle parent, const char *pathname, acpi_handle *ret_handle)
{
	(void)parent; (void)pathname;
	if (ret_handle)
		*ret_handle = NULL;
	return AE_NOT_FOUND;
}

bool i2c_acpi_get_i2c_resource(struct acpi_resource *ares, struct acpi_resource_i2c_serialbus **i2c)
{
	(void)ares;
	if (i2c)
		*i2c = NULL;
	return false;
}

struct i2c_adapter *i2c_acpi_find_adapter_by_handle(void *handle)
{
	(void)handle;
	return NULL;
}
