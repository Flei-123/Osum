// SPDX-License-Identifier: GPL-2.0-only
// shim/drmrt/sscanf.c, the simple_strto* family and guid_gen() of strlib.c against the lib/vsprintf.c contract: where a
// number stops, signs, radix prefixes, field widths, the assigned-count result and the EOF value.
#include <linux/kernel.h>
#include <linux/kstrtox.h>
#include <linux/string.h>
#include <linux/uuid.h>
#include "drmtest.h"

static void test_simple_strto(void)
{
	char *end;
	const char *text = "1366x768";

	drmtest_check(simple_strtol(text, &end, 10) == 1366 && *end == 'x', "simple_strtol stops at the first non-digit");
	drmtest_check(simple_strtol("-42z", &end, 10) == -42 && *end == 'z', "simple_strtol reads a sign");
	drmtest_check(simple_strtoul("0x1fz", &end, 0) == 31 && *end == 'z', "base 0 reads 0x as hex");
	drmtest_check(simple_strtoul("0x1f", &end, 16) == 31, "base 16 accepts the 0x prefix");
	drmtest_check(simple_strtoul("017", &end, 0) == 15, "base 0 reads a leading 0 as octal");
	drmtest_check(simple_strtoul("019", &end, 8) == 1 && *end == '9', "a digit outside the base ends the number");
	text = "abc";
	drmtest_check(simple_strtoul(text, &end, 10) == 0 && end == text, "no digits: value 0 and end at the start");
	drmtest_check(simple_strtoull("18446744073709551615", NULL, 10) == ~0ULL, "simple_strtoull reaches 2^64-1");
	drmtest_check(simple_strtoul("0x", &end, 0) == 0 && *end == 'x', "a bare 0x parses the 0 and stops at x");
}

static void test_sscanf_numbers(void)
{
	unsigned short a = 0, b = 0;
	int d = 0;
	unsigned int hex = 0;
	unsigned long long wide = 0;
	int n = 0;

	drmtest_check(sscanf("12 345", "%hu %hu", &a, &b) == 2 && a == 12 && b == 345, "%hu %hu reads two numbers");
	drmtest_check(sscanf("-7", "%d", &d) == 1 && d == -7, "%d reads a negative number");
	drmtest_check(sscanf("ff", "%x", &hex) == 1 && hex == 255, "%x reads hex without prefix");
	drmtest_check(sscanf("0x10", "%i", &d) == 1 && d == 16, "%i honours the radix prefix");
	drmtest_check(sscanf("123456789012", "%llu", &wide) == 1 && wide == 123456789012ULL, "%llu stores 64 bits");
	d = 0;
	drmtest_check(sscanf("12345", "%3d", &d) == 1 && d == 123, "a field width cuts the number off");
	drmtest_check(sscanf("1 x", "%hu %d", &a, &d) == 1, "a failed conversion returns the count so far");
	drmtest_check(sscanf("5,6", "%hu,%hu", &a, &b) == 2 && a == 5 && b == 6, "literal characters in the format must match");
	drmtest_check(sscanf("5;6", "%hu,%hu", &a, &b) == 1, "a literal mismatch stops the scan");
	drmtest_check(sscanf("", "%d", &d) == -1, "empty input before the first conversion is EOF (-1)");
	drmtest_check(sscanf("42 rest", "%d%n", &d, &n) == 1 && n == 2, "%n stores the consumed length and is not counted");
}

static void test_sscanf_text(void)
{
	char word[8] = "", ch = 0;
	const char *unsupported = "%f"; /* kept out of the literal so the compiler does not check it */
	int v = 0;

	drmtest_check(sscanf("  name 9", "%7s %d", word, &v) == 2 && strcmp(word, "name") == 0 && v == 9, "%s skips leading white space and stops at white space");
	drmtest_check(sscanf("abcdef", "%3s", word) == 1 && strcmp(word, "abc") == 0, "%s honours the field width");
	drmtest_check(sscanf("xy", "%c", &ch) == 1 && ch == 'x', "%c takes one character");
	drmtest_check(sscanf("50%", "%d%%", &v) == 1 && v == 50, "%% matches a literal percent");
	drmtest_check(sscanf("1", unsupported, &v) == 0, "an unsupported conversion ends the scan with the count so far");
}

static void test_guid_gen(void)
{
	guid_t a, b;

	guid_gen(&a);
	guid_gen(&b);
	drmtest_check((a.b[7] >> 4) == 4, "guid_gen sets version 4");
	drmtest_check((a.b[8] >> 6) == 2, "guid_gen sets variant 1");
	drmtest_check(a.b[0] == 0xff && a.b[15] == 0xff, "guid_gen keeps the random bytes outside the marker bits");
	drmtest_check(guid_equal(&a, &b), "the fixed test entropy gives equal GUIDs (no hidden state)");
}

void test_scan(void)
{
	test_simple_strto();
	test_sscanf_numbers();
	test_sscanf_text();
	test_guid_gen();
}
