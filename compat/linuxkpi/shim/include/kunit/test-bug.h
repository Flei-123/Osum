/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_KUNIT_TEST_BUG_H
#define LKPI_KUNIT_TEST_BUG_H
/* The Linux header with CONFIG_KUNIT off: no test is ever running inside a shim module. */
#define kunit_get_current_test() NULL
#define kunit_fail_current_test(fmt, ...) do { } while (0)
#endif
