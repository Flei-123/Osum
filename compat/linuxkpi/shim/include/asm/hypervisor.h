/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_HYPERVISOR_H
#define LKPI_ASM_HYPERVISOR_H
#include <linux/types.h>
/* Whether a hypervisor CPUID leaf is present: the runtime answers from CPUID, the shim assumes bare metal. */
static inline bool hypervisor_is_type(unsigned int type) { (void)type; return false; }
#endif
