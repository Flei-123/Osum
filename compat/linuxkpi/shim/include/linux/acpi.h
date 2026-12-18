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
#endif
