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
/* The shim assumes bare metal. Answering "not native" makes i915 treat a real laptop as a guest (VT-d workarounds,
 * virtual PCH). */
static inline bool hypervisor_is_type(unsigned int type) { return type == X86_HYPER_NATIVE; }
#endif
