/* SPDX-License-Identifier: GPL-2.0-only */
/* The Intel graphics machines the host harness can be (fake_intel.c). */
#ifndef HOSTTEST_FAKE_INTEL_H
#define HOSTTEST_FAKE_INTEL_H

struct fake_intel_machine {
	const char *name;
	unsigned int gpu_id;		/* device << 16 | vendor, 0 = keep the harness variant's ids */
	unsigned int gpu_revision;
	unsigned int gpu_subsystem;	/* subsystem vendor << 16 | subsystem id: i915 keys quirks on it */
	unsigned short gmch_ctrl;
	unsigned int bsm_reg;		/* 0x5c (32-bit base) or 0xc0 (Gen11+, 64-bit pair) */
	unsigned long long bsm;
	unsigned int host_id;
	unsigned int isa_id;
	/* Physical BAR addresses the kernel reports; 0 = the harness buffer's own address. */
	unsigned long long bar0_phys;
	unsigned long long bar2_phys;
	unsigned long long bar2_size;	/* 0 = the harness register page */
};

const struct fake_intel_machine *fake_intel_select(const char *name);
/* Config dword of the GPU for the registers only an Intel GPU has; `present` 0 models a part without them. */
unsigned long long fake_intel_gpu_cfg(const struct fake_intel_machine *m, unsigned long long offset, int present);
/* Host bridge 00.0 and ISA bridge 1f.0; all ones for anything else. */
unsigned long long fake_intel_platcfg(const struct fake_intel_machine *m, unsigned long long devfn,
				      unsigned long long offset);

#endif
