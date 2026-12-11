/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_HYPERVISOR_H
#define LKPI_ASM_HYPERVISOR_H
#include <linux/types.h>
enum x86_hypervisor_type {
	X86_HYPER_NATIVE = 0,
	X86_HYPER_VMWARE,
	X86_HYPER_MS_HYPERV,
	X86_HYPER_XEN_PV,
	X86_HYPER_XEN_HVM,
	X86_HYPER_KVM,
	X86_HYPER_JAILHOUSE,
	X86_HYPER_ACRN,
	X86_HYPER_BHYVE,
};
extern enum x86_hypervisor_type x86_hyper_type;
/* Whether a hypervisor CPUID leaf is present: the runtime answers from CPUID, the shim assumes bare metal. */
static inline bool hypervisor_is_type(unsigned int type) { (void)type; return false; }
#endif
