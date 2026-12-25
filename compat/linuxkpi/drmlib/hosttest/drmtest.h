/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef DRMTEST_H
#define DRMTEST_H
#include <linux/kernel.h>
/* The test files share one freestanding runtime: libtest.c owns the counters, output and WARN accounting. */
void drmtest_check(bool cond, const char *name);
/* One entry point per library under test. */
void test_fence(void);
void test_buddy(void);
void test_ww_mutex(void);
void test_resv(void);
void test_exec(void);
void test_xarray(void);
void test_fence_set(void);
void test_rtmisc(void);
void test_strlib(void);
void test_scan(void);
void test_workers(void);
void test_arch(void);
void test_files(void);
void test_mm(void);
void test_dmabuf(void);
void test_uaccess(void);
void test_i2c(void);
/* Stand-in scheduler (fencetest.c): runs <fn> once, inside the next schedule_timeout(), as the CPU that signals while a waiter sleeps. */
void drmtest_on_sleep(void (*fn)(void));
/* Stand-in flows (flowstub.c): runs <fn> while a lock wait would sleep, as the holder that unlocks; NULL: never. */
void drmtest_on_lock_wait(void (*fn)(void));
/* Library WARNs since the last call; a test that provokes one takes it so the end-of-run check stays about surprises. */
int drmtest_take_warnings(void);
/* Objects the test slab (slabstub.c) has handed out and not got back. */
long drmtest_slab_live(void);
#endif
