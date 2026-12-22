/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_PROCESSOR_H
#define LKPI_ASM_PROCESSOR_H
#include <linux/types.h>
#define X86_VENDOR_INTEL 0
#define X86_VENDOR_AMD 2
/* Only the fields the DRM cache and TTM code read: the boot CPU's identity and its cache line. */
struct cpuinfo_topology {
	u32 apicid;
	u32 initial_apicid;
	u32 pkg_id;
	u32 die_id;
	u32 cu_id;
	u32 core_id;
	u32 logical_pkg_id;
	u32 logical_die_id;
	u32 amd_node_id;
	u32 llc_id;
	u32 l2c_id;
};
struct cpuinfo_x86 { struct cpuinfo_topology topo; union { struct { u8 x86_model; u8 x86; u8 x86_vendor; u8 x86_reserved; }; u32 x86_vfm; }; u8 x86_stepping; u16 x86_clflush_size; u16 x86_cache_alignment; };
extern struct cpuinfo_x86 boot_cpu_data;
/* The shim models one CPU: every logical CPU reads the boot CPU's data. */
#define cpu_data(cpu) boot_cpu_data
void lkpi_time_poll(void);
/* PAUSE: tells the CPU this is a spin-wait loop. The poll lets a jiffies deadline in that loop expire (time.c). */
#define cpu_relax() do { __asm__ volatile("pause" ::: "memory"); lkpi_time_poll(); } while (0)
#define static_cpu_has(feature) boot_cpu_has(feature)
#define X86_FEATURE_CLFLUSH 19
#define X86_FEATURE_PAT 16
#define X86_FEATURE_XMM4_1 51
#define X86_FEATURE_XMM4_2 52
/* CLFLUSH and PAT only. The SSE4 copy loops (drm_cache.c, i915_memcpy.c) would clobber the user's FPU state, which the kernel does
 * not save around module calls; as an inline the compiler can prove those loops dead, and the module check (closure.py) sees it. */
static inline bool boot_cpu_has(unsigned int feature) { return feature == X86_FEATURE_CLFLUSH || feature == X86_FEATURE_PAT; }
#define X86_FEATURE_HYPERVISOR 63
#endif
