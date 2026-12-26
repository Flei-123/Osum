// SPDX-License-Identifier: GPL-2.0-only
#include "fake_intel.h"

#define GPU_GMCH_CTRL 0x50
#define HOST_MCHBAR 0x48
#define MCHBAR_ENABLED 0xfed10001ULL
#define HOST_BRIDGE_DEVFN 0x00
#define ISA_BRIDGE_DEVFN 0xf8
#define HOST_BRIDGE_CLASS 0x06000002ULL
#define ISA_BRIDGE_CLASS 0x06010021ULL
#define ABSENT 0xFFFFFFFFULL

static const struct fake_intel_machine machines[] = {
	/* The default: the variant's own ids with a Kaby Lake's chipset, for a module built with a test id. */
	{ "testid", 0, 0, 0, 0x01c0, 0x5c, 0x7c000001ULL, 0x59048086, 0x9d4e8086, 0, 0, 0 },
	/* HP: Kaby Lake GT2, 8 MiB GGTT, 32 MiB stolen (bit 0 of BSM is its lock), Sunrise Point LP. */
	{ "kbl", 0x59168086, 0x02, 0x103c84da, 0x01c0, 0x5c, 0x7c000001ULL, 0x59048086, 0x9d4e8086, 0, 0, 0 },
	/* Surface Laptop 4: Tiger Lake GT2, 8 MiB GGTT, 64 MiB stolen, both BARs above 4 GiB, 256 MiB aperture. */
	{ "tgl", 0x9a498086, 0x01, 0x14140050, 0x02c0, 0xc0, 0x4c000001ULL, 0x9a148086, 0xa0828086,
	  0x6000000000ULL, 0x4000000000ULL, 256ULL << 20 },
};

static int same(const char *a, const char *b)
{
	while (*a && *a == *b) {
		a++;
		b++;
	}
	return *a == *b;
}

const struct fake_intel_machine *fake_intel_select(const char *name)
{
	unsigned int i;

	for (i = 0; i < sizeof(machines) / sizeof(machines[0]); i++)
		if (same(name, machines[i].name))
			return &machines[i];
	return 0;
}

unsigned long long fake_intel_gpu_cfg(const struct fake_intel_machine *m, unsigned long long offset, int present)
{
	if (!present)
		return 0;
	if (offset == GPU_GMCH_CTRL)
		return m->gmch_ctrl;
	if (offset == m->bsm_reg)
		return m->bsm;
	return 0;
}

unsigned long long fake_intel_platcfg(const struct fake_intel_machine *m, unsigned long long devfn,
				      unsigned long long offset)
{
	if (devfn == HOST_BRIDGE_DEVFN) {
		if (offset == 0x00)
			return m->host_id;
		if (offset == 0x08)
			return HOST_BRIDGE_CLASS;
		if (offset == HOST_MCHBAR)
			return MCHBAR_ENABLED;
		return 0;
	}
	if (devfn == ISA_BRIDGE_DEVFN) {
		if (offset == 0x00)
			return m->isa_id;
		if (offset == 0x08)
			return ISA_BRIDGE_CLASS;
		return 0;
	}
	return ABSENT;
}
