/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_ACPI_H
#define LKPI_LINUX_ACPI_H
#include <linux/kernel.h>
#include <linux/uuid.h>
typedef void *acpi_handle;

#define ACPI_TYPE_INTEGER 1
#define ACPI_TYPE_BUFFER 3

union acpi_object {
	u32 type;
	struct { u32 type; u64 value; } integer;
	struct { u32 type; u32 length; u8 *pointer; } buffer;
};

#define ACPI_HANDLE(dev) ((acpi_handle)0)
#define ACPI_FREE(ptr) ((void)(ptr))

static inline union acpi_object *acpi_evaluate_dsm(acpi_handle handle, const guid_t *guid, u64 rev, u64 func,
						   union acpi_object *argv4)
{
	(void)handle; (void)guid; (void)rev; (void)func; (void)argv4;
	return NULL;
}
#endif
