/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_EFI_H
#define LKPI_LINUX_EFI_H
#include <linux/types.h>
/* The kernel boots through its own loader: no EFI runtime to query. */
static inline bool efi_enabled(int feature) { (void)feature; return false; }
#define EFI_BOOT 0
#endif
