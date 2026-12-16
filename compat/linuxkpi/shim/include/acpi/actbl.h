/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ACPI_ACTBL_H
#define LKPI_ACPI_ACTBL_H
#include <linux/types.h>
/* Common header of every ACPI table; the table-specific structs are not part of the shim. */
struct acpi_table_header { char signature[4]; u32 length; u8 revision; u8 checksum; char oem_id[6]; char oem_table_id[8]; u32 oem_revision; char asl_compiler_id[4]; u32 asl_compiler_revision; };
#endif
