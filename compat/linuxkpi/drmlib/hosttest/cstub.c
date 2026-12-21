// SPDX-License-Identifier: GPL-2.0-only
// C library leaves the freestanding host binary lacks (hostrt.h only has memset/memcpy): what strlib.c and the guid helpers
// call. Written plainly on purpose, they are the oracle-free base the string tests stand on.
#include <linux/types.h>

int memcmp(const void *a, const void *b, size_t count)
{
	const unsigned char *x = a, *y = b;

	for (; count; count--, x++, y++)
		if (*x != *y)
			return *x - *y;
	return 0;
}

size_t strlen(const char *s)
{
	size_t len = 0;

	while (s[len])
		len++;
	return len;
}

size_t strnlen(const char *s, size_t max)
{
	size_t len = 0;

	while (len < max && s[len])
		len++;
	return len;
}

int strncmp(const char *a, const char *b, size_t n)
{
	for (; n && *a && *a == *b; a++, b++, n--)
		;
	return n ? (unsigned char)*a - (unsigned char)*b : 0;
}

int strcmp(const char *a, const char *b)
{
	for (; *a && *a == *b; a++, b++)
		;
	return (unsigned char)*a - (unsigned char)*b;
}

/* Fixed entropy: all ones, so a test sees exactly which bits guid_gen() forces. */
void get_random_bytes(void *buf, size_t len)
{
	unsigned char *out = buf;

	while (len--)
		*out++ = 0xff;
}
