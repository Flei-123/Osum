/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_PROCESSOR_H
#define LKPI_ASM_PROCESSOR_H
#include <linux/types.h>
#define X86_VENDOR_INTEL 0
#define X86_VENDOR_AMD 2
/* Only the fields the DRM cache and TTM code read: the boot CPU's identity and its cache line. */
struct cpuinfo_x86 { u8 x86; u8 x86_vendor; u8 x86_model; u8 x86_stepping; u16 x86_clflush_size; u16 x86_cache_alignment; };
extern struct cpuinfo_x86 boot_cpu_data;
/* PAUSE: tells the CPU this is a spin-wait loop. */
#define cpu_relax() __asm__ volatile("pause" ::: "memory")
bool boot_cpu_has(unsigned int feature);
#define static_cpu_has(feature) boot_cpu_has(feature)
#define X86_FEATURE_CLFLUSH 19
#define X86_FEATURE_PAT 16
#define X86_FEATURE_XMM4_1 51
#define X86_FEATURE_XMM4_2 52
#define X86_FEATURE_HYPERVISOR 63
#endif
