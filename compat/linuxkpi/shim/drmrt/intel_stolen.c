// SPDX-License-Identifier: GPL-2.0-only
// Stolen memory of an Intel GPU, reserved as Linux's early quirk does it (arch/x86/kernel/early-quirks.c): size from the GMCH
// control register, base from BSM, both in the GPU's own config space. Sandy Bridge and later: older parts are sized through
// the host bridge and stay without stolen memory.
#include <drm/intel/i915_drm.h>
#include <drm/intel/i915_pciids.h>
#include <linux/io.h>
#include <linux/ioport.h>
#include <linux/pci.h>
#include <linux/printk.h>
#include <linux/sizes.h>
#include <osum/drmrt.h>

struct resource intel_graphics_stolen_res = { .name = "Graphics Stolen Memory", .end = -1, .flags = IORESOURCE_MEM };

struct stolen_ops {
	u64 (*size)(u16 gmch_ctrl);
	u64 (*base)(struct pci_dev *gpu);
};

static u64 gen6_stolen_size(u16 gmch_ctrl)
{
	return (u64)((gmch_ctrl >> SNB_GMCH_GMS_SHIFT) & SNB_GMCH_GMS_MASK) * SZ_32M;
}

static u64 gen8_stolen_size(u16 gmch_ctrl)
{
	return (u64)((gmch_ctrl >> BDW_GMCH_GMS_SHIFT) & BDW_GMCH_GMS_MASK) * SZ_32M;
}

static u64 chv_stolen_size(u16 gmch_ctrl)
{
	u64 gms = (gmch_ctrl >> SNB_GMCH_GMS_SHIFT) & SNB_GMCH_GMS_MASK;

	/* 32 MiB steps from 0, then 4 MiB steps from 8 MiB (0x11) and from 36 MiB (0x17). */
	if (gms < 0x11)
		return gms * SZ_32M;
	if (gms < 0x17)
		return (gms - 0x11) * SZ_4M + SZ_8M;
	return (gms - 0x17) * SZ_4M + 36 * SZ_1M;
}

static u64 gen9_stolen_size(u16 gmch_ctrl)
{
	u64 gms = (gmch_ctrl >> BDW_GMCH_GMS_SHIFT) & BDW_GMCH_GMS_MASK;

	/* 32 MiB steps up to 0xef, then 4 MiB steps from 4 MiB. */
	if (gms < 0xf0)
		return gms * SZ_32M;
	return (gms - 0xf0) * SZ_4M + SZ_4M;
}

static u64 bsm_stolen_base(struct pci_dev *gpu)
{
	u32 bsm;

	pci_read_config_dword(gpu, INTEL_BSM, &bsm);
	return bsm & INTEL_BSM_MASK;
}

static u64 gen11_stolen_base(struct pci_dev *gpu)
{
	u32 low, high;

	pci_read_config_dword(gpu, INTEL_GEN11_BSM_DW0, &low);
	pci_read_config_dword(gpu, INTEL_GEN11_BSM_DW1, &high);
	return (u64)high << 32 | (low & INTEL_BSM_MASK);
}

static const struct stolen_ops gen6_ops = { gen6_stolen_size, bsm_stolen_base };
static const struct stolen_ops gen8_ops = { gen8_stolen_size, bsm_stolen_base };
static const struct stolen_ops chv_ops = { chv_stolen_size, bsm_stolen_base };
static const struct stolen_ops gen9_ops = { gen9_stolen_size, bsm_stolen_base };
static const struct stolen_ops gen11_ops = { gen9_stolen_size, gen11_stolen_base };

static const struct pci_device_id stolen_ids[] = {
	INTEL_VLV_IDS(INTEL_VGA_DEVICE, &gen6_ops),
	INTEL_SNB_IDS(INTEL_VGA_DEVICE, &gen6_ops),
	INTEL_IVB_IDS(INTEL_VGA_DEVICE, &gen6_ops),
	INTEL_HSW_IDS(INTEL_VGA_DEVICE, &gen6_ops),
	INTEL_BDW_IDS(INTEL_VGA_DEVICE, &gen8_ops),
	INTEL_CHV_IDS(INTEL_VGA_DEVICE, &chv_ops),
	INTEL_SKL_IDS(INTEL_VGA_DEVICE, &gen9_ops),
	INTEL_BXT_IDS(INTEL_VGA_DEVICE, &gen9_ops),
	INTEL_KBL_IDS(INTEL_VGA_DEVICE, &gen9_ops),
	INTEL_CFL_IDS(INTEL_VGA_DEVICE, &gen9_ops),
	INTEL_WHL_IDS(INTEL_VGA_DEVICE, &gen9_ops),
	INTEL_CML_IDS(INTEL_VGA_DEVICE, &gen9_ops),
	INTEL_GLK_IDS(INTEL_VGA_DEVICE, &gen9_ops),
	INTEL_CNL_IDS(INTEL_VGA_DEVICE, &gen9_ops),
	INTEL_ICL_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_EHL_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_JSL_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_TGL_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_RKL_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_ADLS_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_ADLP_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_ADLN_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_RPLS_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_RPLU_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	INTEL_RPLP_IDS(INTEL_VGA_DEVICE, &gen11_ops),
	{ }
};

void lkpi_intel_stolen_reserve(void)
{
	struct pci_dev *gpu = pci_get_class(PCI_CLASS_DISPLAY_VGA << 8, NULL);
	const struct pci_device_id *id = gpu ? pci_match_id(stolen_ids, gpu) : NULL;
	const struct stolen_ops *ops;
	u64 base, size;
	u16 gmch_ctrl;

	if (!id)
		return;
	ops = (const struct stolen_ops *)id->driver_data;
	pci_read_config_word(gpu, SNB_GMCH_CTRL, &gmch_ctrl);
	size = ops->size(gmch_ctrl);
	base = ops->base(gpu);
	if (!size || !base)
		return;
	intel_graphics_stolen_res.start = base;
	intel_graphics_stolen_res.end = base + size - 1;
	_printk("lkpi: Intel graphics stolen memory: %llu MiB at 0x%llx\n", size >> 20, base);
}
