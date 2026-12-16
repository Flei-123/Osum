/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_CPU_DEVICE_ID_H
#define LKPI_ASM_CPU_DEVICE_ID_H
#include <asm/processor.h>
/* 6.12 packing of vendor/family/model into one word (asm/cpu_device_id.h). */
#define VFM_MODEL_BIT 0
#define VFM_FAMILY_BIT 8
#define VFM_VENDOR_BIT 16
#define VFM_MAKE(_vendor, _family, _model) (((_model) << VFM_MODEL_BIT) | ((_family) << VFM_FAMILY_BIT) | ((_vendor) << VFM_VENDOR_BIT))
#define VFM_MODEL_MASK 0x000000ff
#define VFM_FAMILY_MASK 0x0000ff00
#define VFM_VENDOR_MASK 0xffff0000
#define VFM_MODEL(vfm) (((vfm) & VFM_MODEL_MASK) >> VFM_MODEL_BIT)
#define VFM_FAMILY(vfm) (((vfm) & VFM_FAMILY_MASK) >> VFM_FAMILY_BIT)
#define VFM_VENDOR(vfm) (((vfm) & VFM_VENDOR_MASK) >> VFM_VENDOR_BIT)
#endif
