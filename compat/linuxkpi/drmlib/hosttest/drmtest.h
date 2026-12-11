/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef DRMTEST_H
#define DRMTEST_H
#include <linux/kernel.h>
/* The test files share one freestanding runtime: libtest.c owns the counters, output and WARN accounting. */
void drmtest_check(bool cond, const char *name);
/* One entry point per library under test. */
void test_fence(void);
void test_buddy(void);
#endif
