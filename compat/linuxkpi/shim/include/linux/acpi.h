/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_ACPI_H
#define LKPI_LINUX_ACPI_H
#include <linux/kernel.h>
#include <linux/list.h>
#include <linux/uuid.h>
typedef void *acpi_handle;
typedef u32 acpi_status;
#define AE_OK 0
#define ACPI_SUCCESS(a) (!(a))
#define ACPI_FAILURE(a) (a)

#define ACPI_TYPE_INTEGER 1
#define ACPI_TYPE_STRING 2
#define ACPI_TYPE_PACKAGE 4
#define ACPI_TYPE_BUFFER 3

union acpi_object {
	u32 type;
	struct { u32 type; u64 value; } integer;
	struct { u32 type; u32 length; u8 *pointer; } buffer;
	struct { u32 type; u32 length; char *pointer; } string;
	struct { u32 type; u32 count; union acpi_object *elements; } package;
};

struct acpi_buffer {
	u64 length;
	void *pointer;
};
#define ACPI_ALLOCATE_BUFFER ((u64)-1)
#define ACPI_ALLOCATE_LOCAL_BUFFER ((u64)-2)
struct acpi_object_list {
	u32 count;
	union acpi_object *pointer;
};
struct acpi_bus_event {
	struct list_head node;
	char device_class[20];
	char bus_id[15];
	u32 type;
	u32 data;
};
#define ACPI_HANDLE(dev) ((acpi_handle)0)
struct acpi_device;
#define ACPI_COMPANION(dev) ((struct acpi_device *)NULL)
#define ACPI_FREE(ptr) ((void)(ptr))

static inline union acpi_object *acpi_evaluate_dsm(acpi_handle handle, const guid_t *guid, u64 rev, u64 func,
						   union acpi_object *argv4)
{
	(void)handle; (void)guid; (void)rev; (void)func; (void)argv4;
	return NULL;
}
static inline union acpi_object *acpi_evaluate_dsm_typed(acpi_handle handle, const guid_t *guid, u64 rev, u64 func,
							 union acpi_object *argv4, u32 type)
{
	(void)type;
	return acpi_evaluate_dsm(handle, guid, rev, func, argv4);
}
static inline bool acpi_check_dsm(acpi_handle handle, const guid_t *guid, u64 rev, u64 funcs)
{
	(void)handle; (void)guid; (void)rev; (void)funcs;
	return false;
}
#ifndef AE_NOT_FOUND
#define AE_NOT_FOUND 0x0005
#endif
#ifndef ACPI_FULL_PATHNAME
#define ACPI_FULL_PATHNAME 0
#endif
#ifndef ACPI_SINGLE_NAME
#define ACPI_SINGLE_NAME 2
#endif
typedef u64 acpi_size;
#ifndef AE_NOT_EXIST
#define AE_NOT_EXIST 0x0006
#endif
#define ACPI_ID_LEN 16
#include <acpi/actbl.h>
/* ACPICA resource descriptors (the real acrestyp.h is pinned for the DRM ladders; it needs these base types). */
#define ACPI_UUID_LENGTH 16
#include <linux/stddef.h>
#define ACPI_FLEX_ARRAY(TYPE, NAME) DECLARE_FLEX_ARRAY(TYPE, NAME)
typedef u64 acpi_physical_address;
typedef u64 acpi_io_address;
typedef u64 acpi_integer;
#if __has_include(<acpi/acrestyp.h>)
#include <acpi/acrestyp.h>
#endif
struct fwnode_handle;
struct notifier_block;
int acpi_dev_get_resources(struct acpi_device *adev, struct list_head *list,
			   int (*preproc)(struct acpi_resource *, void *), void *preproc_data);
void acpi_dev_free_resource_list(struct list_head *list);
acpi_handle acpi_device_handle(struct acpi_device *adev);
struct acpi_device *acpi_find_child_device(struct acpi_device *parent, u64 address, bool check_children);
struct fwnode_handle *acpi_fwnode_handle(struct acpi_device *adev);
acpi_status acpi_get_handle(acpi_handle parent, const char *pathname, acpi_handle *ret_handle);
int register_acpi_notifier(struct notifier_block *nb);
int unregister_acpi_notifier(struct notifier_block *nb);
struct acpi_buffer;
static inline acpi_status acpi_get_name(acpi_handle handle, u32 name_type, struct acpi_buffer *ret_path) { (void)handle; (void)name_type; (void)ret_path; return AE_NOT_FOUND; }
/* No ACPI companion is ever attached to a device here, so there is no glue table to register with. */
struct device;
struct acpi_bus_type { const char *name; bool (*match)(struct device *dev); struct acpi_device *(*find_companion)(struct device *dev); };
static inline int register_acpi_bus_type(struct acpi_bus_type *type) { (void)type; return 0; }
static inline int unregister_acpi_bus_type(struct acpi_bus_type *type) { (void)type; return 0; }
#define to_acpi_device_node(fwnode) ((void)(fwnode), (struct acpi_device *)NULL)
#endif
