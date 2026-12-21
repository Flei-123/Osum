// SPDX-License-Identifier: GPL-2.0-only
// Tests for drmrt/int128.c (__udivti3/__divti3) and drmrt/arch_x86.c (DMI matching, TTM caching prot, CPU metadata).
#include <asm/cacheflush.h>
#include <asm/processor.h>
#include <drm/ttm/ttm_caching.h>
#include <linux/dmi.h>
#include <linux/pgtable.h>
#include <linux/utsname.h>
#include <video/cmdline.h>
#include <video/nomodeset.h>
#include "drmtest.h"

extern unsigned __int128 __udivti3(unsigned __int128 a, unsigned __int128 b);
extern __int128 __divti3(__int128 a, __int128 b);

static int dmi_cb_hits;
static int dmi_stop_cb(const struct dmi_system_id *id)
{
	(void)id;
	dmi_cb_hits++;
	return 1;
}

static int dmi_cont_cb(const struct dmi_system_id *id)
{
	(void)id;
	dmi_cb_hits++;
	return 0;
}

static void test_int128(void)
{
	unsigned __int128 big = ((unsigned __int128)1 << 80) + 12345;
	unsigned __int128 q = __udivti3(big, 1000000ULL);
	__int128 sq = __divti3(-((__int128)1 << 70), (__int128)1 << 10);

	drmtest_check(q == ((((unsigned __int128)1 << 80) + 12345) / 1000000ULL), "udivti3 handles >64-bit numerator");
	drmtest_check(__udivti3(7, 10) == 0, "udivti3 returns 0 when numerator < denominator");
	drmtest_check(__udivti3(99, 0) == 0, "udivti3 guards against divide by zero");
	drmtest_check(sq == -((__int128)1 << 60), "divti3 preserves negative sign across 64-bit boundary");
	drmtest_check(__divti3(-((__int128)1 << 70), -((__int128)1 << 10)) == ((__int128)1 << 60), "divti3 cancels double negative");
}

static void test_dmi_and_arch(void)
{
	static const struct dmi_system_id tbl[] = {
		{ .ident = "Other", .matches = { DMI_MATCH(DMI_SYS_VENDOR, "OtherCorp") }, .callback = dmi_cont_cb },
		{ .ident = "HP", .matches = { DMI_MATCH(DMI_SYS_VENDOR, "HP"), DMI_MATCH(DMI_PRODUCT_NAME, "ProBook") }, .callback = dmi_cont_cb },
		{ .ident = "HP-All", .matches = { DMI_MATCH(DMI_SYS_VENDOR, "HP") }, .callback = dmi_stop_cb },
		{ .ident = "AfterStop", .matches = { DMI_MATCH(DMI_SYS_VENDOR, "HP") }, .callback = dmi_cont_cb },
		{ }
	};
	pgprot_t base = __pgprot(0);
	const struct dmi_system_id *m;

	lkpi_dmi_set_field(DMI_SYS_VENDOR, "HP Inc.");
	lkpi_dmi_set_field(DMI_PRODUCT_NAME, "HP ProBook 450 G5");
	m = dmi_first_match(tbl);
	drmtest_check(m && m == &tbl[1], "dmi_first_match matches substring across multiple slots");
	dmi_cb_hits = 0;
	drmtest_check(dmi_check_system(tbl) == 2 && dmi_cb_hits == 2, "dmi_check_system stops when a callback returns non-zero");
	drmtest_check(dmi_match(DMI_SYS_VENDOR, "HP Inc.") && !dmi_match(DMI_SYS_VENDOR, "HP"), "dmi_match requires exact equality");
	lkpi_dmi_set_field(DMI_SYS_VENDOR, NULL);
	lkpi_dmi_set_field(DMI_PRODUCT_NAME, NULL);

	drmtest_check(pgprot_val(ttm_prot_from_caching(ttm_cached, base)) == 0, "ttm_prot_from_caching keeps cached unchanged");
	drmtest_check(pgprot_val(ttm_prot_from_caching(ttm_write_combined, base)) == pgprot_val(pgprot_writecombine(base)), "ttm_prot_from_caching maps WC");
	drmtest_check(pgprot_val(ttm_prot_from_caching(ttm_uncached, base)) == pgprot_val(pgprot_noncached(base)), "ttm_prot_from_caching maps UC");
	drmtest_check(boot_cpu_data.x86_clflush_size == 64 && boot_cpu_has(X86_FEATURE_CLFLUSH) && pat_enabled(), "x86 cpu metadata reports CLFLUSH+PAT");
	drmtest_check(!boot_cpu_has(X86_FEATURE_XMM4_1), "XMM4_1 stays off so i915_memcpy avoids kernel FPU");
	drmtest_check(init_utsname()->sysname[0] == 'O' && !video_firmware_drivers_only() && !video_get_options("HDMI-A-1"), "utsname and video options sane");
}

void test_arch(void)
{
	test_int128();
	test_dmi_and_arch();
}
