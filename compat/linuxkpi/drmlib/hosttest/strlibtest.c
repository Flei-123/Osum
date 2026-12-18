// SPDX-License-Identifier: GPL-2.0-only
// shim/drmrt/strlib.c against the documented behaviour of lib/string.c and lib/kstrtox.c: terminator rules, truncation
// results, base prefixes, the range/format error split, and the uuid/guid helpers of the header.
#include <linux/string.h>
#include <linux/uuid.h>
#include <linux/bsearch.h>
#include <linux/errno.h>
#include <linux/slab.h>
#include "drmtest.h"

static void test_search_and_copy(void)
{
	char buf[8] = "a,b;c", word[] = "hello";
	char *cursor = buf, spaced[] = "  keep me \t\n";
	const char *names[] = { "off", "on", "auto", NULL };

	drmtest_check(strchr(word, 'l') == word + 2, "strchr finds the first match");
	drmtest_check(strchr(word, '\0') == word + 5, "strchr('\\0') returns the terminator");
	drmtest_check(strchr("hello", 'z') == NULL, "strchr without a match is NULL");
	drmtest_check(strrchr("a/b/c", '/') && strcmp(strrchr("a/b/c", '/'), "/c") == 0, "strrchr finds the last match");
	drmtest_check(strnchr("abcdef", 3, 'd') == NULL && strnchr("abcdef", 4, 'd') != NULL, "strnchr stops after count characters");
	drmtest_check(strcmp(strsep(&cursor, ",;"), "a") == 0 && strcmp(strsep(&cursor, ",;"), "b") == 0, "strsep cuts at the first delimiter");
	drmtest_check(strcmp(strsep(&cursor, ",;"), "c") == 0 && cursor == NULL && strsep(&cursor, ",") == NULL, "strsep returns the rest, then NULL");
	drmtest_check(strcmp(strim(spaced), "keep me") == 0, "strim drops leading and trailing white space");
	drmtest_check(match_string(names, 4, "auto") == 2 && match_string(names, 4, "x") == -EINVAL, "match_string: index or -EINVAL, NULL ends the array");
}

static void test_bounded_copies(void)
{
	char small[4], cat[8] = "ab";
	u32 w32[3] = { 0, 0, 0 };
	u64 w64[2] = { 0, 0 };
	u8 haystack[6] = { 7, 7, 7, 9, 7, 7 };

	drmtest_check(strscpy(small, "abc", sizeof(small)) == 3 && strcmp(small, "abc") == 0, "strscpy returns the length when it fits");
	drmtest_check(strscpy(small, "abcdef", sizeof(small)) == -E2BIG && strcmp(small, "abc") == 0, "strscpy truncates, terminates and says -E2BIG");
	drmtest_check(strscpy(small, "x", 0) == -E2BIG, "strscpy with size 0 is -E2BIG");
	drmtest_check(strlcat(cat, "cd", sizeof(cat)) == 4 && strcmp(cat, "abcd") == 0, "strlcat appends and returns the full length");
	drmtest_check(strlcat(cat, "efghij", sizeof(cat)) == 10 && strcmp(cat, "abcdefg") == 0, "strlcat truncates but still reports what it wanted");
	strcpy(cat, "hi");
	drmtest_check(strcmp(cat, "hi") == 0, "strcpy copies the terminator");
	memset32(w32, 0xdeadbeef, 2);
	drmtest_check(w32[0] == 0xdeadbeef && w32[1] == 0xdeadbeef && w32[2] == 0, "memset32 fills count words, not count bytes");
	memset64(w64, 0x1122334455667788ULL, 1);
	drmtest_check(w64[0] == 0x1122334455667788ULL && w64[1] == 0, "memset64 fills count words");
	drmtest_check(memchr_inv(haystack, 7, sizeof(haystack)) == haystack + 3, "memchr_inv finds the first byte that differs");
}

static int cmp_int(const void *key, const void *elt)
{
	return *(const int *)key - *(const int *)elt;
}

static void test_numbers(void)
{
	unsigned long long ull;
	long long ll;
	unsigned int ui;
	u8 byte;
	int si;
	bool flag;
	int sorted[] = { 1, 3, 5, 7, 9, 11 }, key = 9, missing = 4;

	drmtest_check(kstrtoull("0x1F", 0, &ull) == 0 && ull == 31, "kstrtoull base 0 reads 0x as hex");
	drmtest_check(kstrtoull("017", 0, &ull) == 0 && ull == 15, "kstrtoull base 0 reads a leading 0 as octal");
	drmtest_check(kstrtoull("42\n", 10, &ull) == 0 && ull == 42, "kstrtoull accepts one trailing newline");
	drmtest_check(kstrtoull("42x", 10, &ull) == -EINVAL && kstrtoull("", 10, &ull) == -EINVAL, "kstrtoull: junk and empty input are -EINVAL");
	drmtest_check(kstrtoull("18446744073709551616", 10, &ull) == -ERANGE, "kstrtoull: 2^64 is -ERANGE");
	drmtest_check(kstrtoull("18446744073709551615", 10, &ull) == 0 && ull == ~0ULL, "kstrtoull: 2^64-1 fits");
	drmtest_check(kstrtou8("255", 10, &byte) == 0 && byte == 255 && kstrtou8("256", 10, &byte) == -ERANGE, "kstrtou8 range edge 255/256");
	drmtest_check(kstrtouint("ff", 16, &ui) == 0 && ui == 255, "kstrtouint with an explicit base");
	drmtest_check(kstrtoll("-9223372036854775808", 10, &ll) == 0 && ll == (-9223372036854775807LL - 1), "kstrtoll reaches LLONG_MIN");
	drmtest_check(kstrtoint("-2147483649", 10, &si) == -ERANGE && kstrtoint("-12", 10, &si) == 0 && si == -12, "kstrtoint: int range edge and sign");
	drmtest_check(kstrtobool("on", &flag) == 0 && flag && kstrtobool("off", &flag) == 0 && !flag, "kstrtobool on/off");
	drmtest_check(kstrtobool("Y", &flag) == 0 && flag && kstrtobool("0", &flag) == 0 && !flag && kstrtobool("maybe", &flag) == -EINVAL,
		      "kstrtobool y/0 and an unknown word");
	drmtest_check(bsearch(&key, sorted, 6, sizeof(int), cmp_int) == sorted + 4 && bsearch(&missing, sorted, 6, sizeof(int), cmp_int) == NULL,
		      "bsearch finds a member and reports a miss");
}

static void test_guid(void)
{
	guid_t a = GUID_INIT(0x11223344, 0x5566, 0x7788, 1, 2, 3, 4, 5, 6, 7, 8), b, zero = { { 0 } };

	guid_copy(&b, &a);
	drmtest_check(guid_equal(&a, &b) && !guid_is_null(&b) && guid_is_null(&zero), "guid_copy/equal/is_null");
	b.b[15] ^= 1;
	drmtest_check(!guid_equal(&a, &b), "guid_equal sees the last byte");
	drmtest_check(uuid_is_valid("11223344-5566-7788-0102-030405060708") && !uuid_is_valid("11223344-5566-7788-0102-03040506070")
		      && !uuid_is_valid("1122334455667788010203040506070809ab") && !uuid_is_valid("11223344-5566-7788-0102-03040506070g"),
		      "uuid_is_valid: shape, length, dash positions, hex digits");
}

static void test_const_strings(void)
{
	const char *text = "driver-name";
	const char *copy = kstrdup_const(text, GFP_KERNEL);

	drmtest_check(copy && copy != text && strcmp(copy, text) == 0, "kstrdup_const returns a private copy with the same text");
	kfree_const(copy);
	drmtest_check(kstrdup_const(NULL, GFP_KERNEL) == NULL, "kstrdup_const of NULL is NULL");
}

void test_strlib(void)
{
	test_const_strings();
	test_search_and_copy();
	test_bounded_copies();
	test_numbers();
	test_guid();
}
