// SPDX-License-Identifier: GPL-2.0-only
// x86 CPU metadata, cache/FPU helpers, DMI table matching, TTM caching protection and boot video options for DRM.
#include <asm/cacheflush.h>
#include <asm/fpu/api.h>
#include <asm/processor.h>
#include <asm/tsc.h>
#include <drm/intel/i915_drm.h>
#include <drm/ttm/ttm_caching.h>
#include <linux/dmi.h>
#include <linux/ioport.h>
#include <linux/kernel.h>
#include <linux/pgtable.h>
#include <linux/string.h>
#include <linux/utsname.h>
#include <video/cmdline.h>
#include <video/nomodeset.h>

struct cpuinfo_x86 boot_cpu_data = {
	.x86 = 6,
	.x86_vendor = X86_VENDOR_INTEL,
	.x86_clflush_size = 64,
	.x86_cache_alignment = 64,
};

unsigned int tsc_khz = 2000000;
int oops_in_progress;

/* Empty stolen resource by default: early boot does not reserve BIOS stolen separately, i915 falls back to BDSM. */
struct resource intel_graphics_stolen_res = {
	.name = "Graphics Stolen Memory",
};

bool pat_enabled(void)
{
	return true;
}

void clflushopt(volatile void *addr)
{
	__asm__ volatile("clflush %0" : "+m" (*(volatile char *)addr) :: "memory");
}

int wbinvd_on_all_cpus(void)
{
	__asm__ volatile("wbinvd" ::: "memory");
	return 0;
}

/*
 * Module code runs on the stack of whatever task called it, and nobody saved that task's vector registers. One save area is
 * enough: the shim is serialized, and Linux forbids nesting too.
 */
static u8 fpu_state[512] __aligned(16);
static bool fpu_in_use;

void kernel_fpu_begin(void)
{
	WARN_ON(fpu_in_use);
	fpu_in_use = true;
	__asm__ volatile("fxsave %0" : "=m" (fpu_state));
}

void kernel_fpu_end(void)
{
	__asm__ volatile("fxrstor %0" :: "m" (fpu_state));
	fpu_in_use = false;
}

static struct new_utsname osum_utsname = {
	.sysname = "OrientOS",
	.nodename = "osum",
	.release = "6.12.101-osum",
	.version = "OrientOS-linuxkpi",
	.machine = "x86_64",
};

struct new_utsname *init_utsname(void)
{
	return &osum_utsname;
}

pgprot_t ttm_prot_from_caching(enum ttm_caching caching, pgprot_t tmp)
{
	if (caching == ttm_cached)
		return tmp;
	if (caching == ttm_write_combined)
		return pgprot_writecombine(tmp);
	return pgprot_noncached(tmp);
}

bool video_firmware_drivers_only(void)
{
	return false;
}

const char *video_get_options(const char *name)
{
	(void)name;
	return NULL;
}

#define DMI_SLOTS_MAX 16
static const char *dmi_fields[DMI_SLOTS_MAX];

void lkpi_dmi_set_field(enum dmi_field field, const char *value)
{
	if ((unsigned int)field < DMI_SLOTS_MAX)
		dmi_fields[field] = value;
}

const char *dmi_get_system_info(int field)
{
	if ((unsigned int)field >= DMI_SLOTS_MAX)
		return NULL;
	return dmi_fields[field];
}

static bool str_contains(const char *haystack, const char *needle)
{
	size_t nlen = strlen(needle);
	size_t i;

	if (!nlen)
		return true;
	for (i = 0; haystack[i]; i++) {
		if (haystack[i] == needle[0] && strncmp(haystack + i, needle, nlen) == 0)
			return true;
	}
	return false;
}

bool dmi_match(enum dmi_field f, const char *str)
{
	const char *val = dmi_get_system_info(f);

	if (!val || !str)
		return val == str;
	return strcmp(val, str) == 0;
}

static bool dmi_id_matches(const struct dmi_system_id *dmi)
{
	int i;

	for (i = 0; i < 4; i++) {
		int s = dmi->matches[i].slot;
		const char *val;

		if (s == DMI_NONE)
			break;
		val = dmi_get_system_info(s);
		if (!val || !str_contains(val, dmi->matches[i].substr))
			return false;
	}
	return true;
}

const struct dmi_system_id *dmi_first_match(const struct dmi_system_id *list)
{
	const struct dmi_system_id *d;

	if (!list)
		return NULL;
	for (d = list; d->ident || d->matches[0].slot != DMI_NONE; d++) {
		if (dmi_id_matches(d))
			return d;
	}
	return NULL;
}

int dmi_check_system(const struct dmi_system_id *list)
{
	const struct dmi_system_id *d;
	int count = 0;

	if (!list)
		return 0;
	for (d = list; d->ident || d->matches[0].slot != DMI_NONE; d++) {
		if (!dmi_id_matches(d))
			continue;
		count++;
		if (d->callback && d->callback(d))
			break;
	}
	return count;
}
