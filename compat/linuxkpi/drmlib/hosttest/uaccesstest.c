// SPDX-License-Identifier: GPL-2.0-only
// shim/drmrt/uaccess.c against the Linux contract: the result is the number of bytes NOT copied, a refused range copies
// nothing and clears the destination, the nul-terminated duplicate and the bool parser of a user buffer.
#include <linux/uaccess.h>
#include <linux/err.h>
#include <linux/slab.h>
#include <linux/string.h>
#include "drmtest.h"

#define BUF 8

static void test_copies(void)
{
	char src[BUF] = "abcdefg", dst[BUF];
	unsigned long wrap = ~0UL - 3;

	memset(dst, 'x', sizeof(dst));
	drmtest_check(copy_from_user(dst, src, BUF) == 0 && memcmp(dst, src, BUF) == 0, "copy_from_user copies and reports 0 bytes left");
	memset(dst, 'x', sizeof(dst));
	drmtest_check(copy_to_user(dst, src, BUF) == 0 && memcmp(dst, src, BUF) == 0, "copy_to_user copies and reports 0 bytes left");
	memset(dst, 'x', sizeof(dst));
	drmtest_check(copy_from_user(dst, NULL, BUF) == BUF && dst[0] == 0 && dst[BUF - 1] == 0, "copy_from_user from NULL copies nothing and clears the destination");
	drmtest_check(copy_from_user(dst, (const void *)wrap, BUF) == BUF, "copy_from_user refuses a range that wraps around");
	memset(dst, 'x', sizeof(dst));
	drmtest_check(copy_to_user(NULL, src, BUF) == BUF && dst[0] == 'x', "copy_to_user to NULL copies nothing");
	drmtest_check(copy_from_user(dst, NULL, 0) == 0, "an empty copy never fails");
	drmtest_check(access_ok(src, BUF) && !access_ok(NULL, 1) && !access_ok((void *)wrap, BUF) && access_ok(NULL, 0), "access_ok: valid buffer yes, NULL/wrap no, empty range yes");
	memset(dst, 'x', sizeof(dst));
	drmtest_check(__copy_from_user_inatomic(dst, src, BUF) == 0 && copy_from_user_inatomic_nontemporal(dst, NULL, BUF) == BUF && __copy_to_user_inatomic(NULL, src, BUF) == BUF,
		      "the atomic and non-temporal variants follow the same contract");
}

static void test_dup_and_bool(void)
{
	char text[] = "hello", *dup;
	bool value = false;
	int number = 0;

	dup = memdup_user_nul(text, 3);
	drmtest_check(!IS_ERR(dup) && dup[0] == 'h' && dup[2] == 'l' && dup[3] == '\0', "memdup_user_nul copies and terminates");
	if (!IS_ERR(dup))
		kfree(dup);
	drmtest_check(PTR_ERR(memdup_user_nul(NULL, 3)) == -EFAULT, "memdup_user_nul of an unreadable range is -EFAULT");
	drmtest_check(kstrtobool_from_user("1\n", 2, &value) == 0 && value, "kstrtobool_from_user reads '1'");
	drmtest_check(kstrtobool_from_user("off", 3, &value) == 0 && !value, "kstrtobool_from_user reads 'off'");
	drmtest_check(kstrtobool_from_user("zz", 2, &value) == -EINVAL, "kstrtobool_from_user refuses garbage");
	drmtest_check(kstrtobool_from_user(NULL, 2, &value) == -EFAULT, "kstrtobool_from_user of an unreadable buffer is -EFAULT");
	drmtest_check(kstrtoint_from_user("-42\n", 4, 10, &number) == 0 && number == -42, "kstrtoint_from_user reads a negative decimal");
	drmtest_check(kstrtoint_from_user("0x10", 4, 0, &number) == 0 && number == 16, "kstrtoint_from_user honours base 0");
	drmtest_check(kstrtoint_from_user("12ab", 4, 10, &number) == -EINVAL, "kstrtoint_from_user refuses garbage");
	drmtest_check(kstrtoint_from_user(NULL, 2, 10, &number) == -EFAULT, "kstrtoint_from_user of an unreadable buffer is -EFAULT");
}

void test_uaccess(void)
{
	test_copies();
	test_dup_and_bool();
}
