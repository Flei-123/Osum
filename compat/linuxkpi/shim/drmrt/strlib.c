// SPDX-License-Identifier: GPL-2.0-only
// String and number helpers the DRM drivers call (module parameters, debugfs writes, VBT/EDID names). Behaviour follows
// lib/string.c and lib/kstrtox.c where callers depend on it: terminator handling of strchr, the -E2BIG/-ERANGE/-EINVAL
// split of strscpy and kstrto*, a single trailing newline accepted by kstrto*.
#include <linux/string.h>
#include <linux/kernel.h>
#include <linux/ctype.h>
#include <linux/errno.h>

char *strchr(const char *s, int c)
{
	for (; *s != (char)c; s++)
		if (*s == '\0')
			return NULL;
	return (char *)s;
}

char *strrchr(const char *s, int c)
{
	const char *last = NULL;

	do {
		if (*s == (char)c)
			last = s;
	} while (*s++);
	return (char *)last;
}

char *strnchr(const char *s, size_t count, int c)
{
	for (; count-- && *s != '\0'; s++)
		if (*s == (char)c)
			return (char *)s;
	return (c == '\0' && count != (size_t)-1) ? (char *)s : NULL;
}

char *strcpy(char *dst, const char *src)
{
	char *out = dst;

	while ((*out++ = *src++) != '\0')
		;
	return dst;
}

size_t strlcat(char *dst, const char *src, size_t size)
{
	size_t dst_len = strnlen(dst, size), src_len = strlen(src);

	if (dst_len == size)
		return size + src_len;
	if (src_len >= size - dst_len)
		src_len = size - dst_len - 1;
	memcpy(dst + dst_len, src, src_len);
	dst[dst_len + src_len] = '\0';
	return dst_len + strlen(src);
}

/* Copies at most size - 1 bytes and always terminates; -E2BIG when the source did not fit (the copy is still valid). */
ssize_t strscpy(char *dst, const char *src, size_t size)
{
	size_t len;

	if (size == 0 || size > INT_MAX)
		return -E2BIG;
	len = strnlen(src, size);
	if (len == size) {
		memcpy(dst, src, size - 1);
		dst[size - 1] = '\0';
		return -E2BIG;
	}
	memcpy(dst, src, len + 1);
	return len;
}

char *strsep(char **stringp, const char *delim)
{
	char *start = *stringp, *p;

	if (!start)
		return NULL;
	for (p = start; *p; p++) {
		if (strchr(delim, *p)) {
			*p = '\0';
			*stringp = p + 1;
			return start;
		}
	}
	*stringp = NULL;
	return start;
}

/* Trims trailing white space in place and returns the first non-space character. */
char *strim(char *s)
{
	size_t len;

	while (isspace((unsigned char)*s))
		s++;
	len = strlen(s);
	while (len && isspace((unsigned char)s[len - 1]))
		s[--len] = '\0';
	return s;
}

void *memchr_inv(const void *start, int c, size_t bytes)
{
	const u8 *p = start;
	size_t i;

	for (i = 0; i < bytes; i++)
		if (p[i] != (u8)c)
			return (void *)(p + i);
	return NULL;
}

int match_string(const char *const *array, size_t n, const char *string)
{
	size_t index;

	for (index = 0; index < n && array[index]; index++)
		if (strcmp(array[index], string) == 0)
			return index;
	return -EINVAL;
}

void *memset32(u32 *dst, u32 value, size_t count)
{
	size_t i;

	for (i = 0; i < count; i++)
		dst[i] = value;
	return dst;
}

void *memset64(u64 *dst, u64 value, size_t count)
{
	size_t i;

	for (i = 0; i < count; i++)
		dst[i] = value;
	return dst;
}

void *bsearch(const void *key, const void *base, size_t num, size_t size, int (*cmp)(const void *key, const void *elt))
{
	while (num > 0) {
		size_t mid = num / 2;
		const char *elt = (const char *)base + mid * size;
		int rc = cmp(key, elt);

		if (rc == 0)
			return (void *)elt;
		if (rc > 0) {
			base = elt + size;
			num -= mid + 1;
		} else {
			num = mid;
		}
	}
	return NULL;
}

/* Base 0 = C prefixes (0x hex, 0 octal); one trailing newline is allowed, anything else after the digits is -EINVAL. */
int kstrtoull(const char *s, unsigned int base, unsigned long long *res)
{
	unsigned long long value = 0;
	bool any = false;

	if (*s == '+')
		s++;
	if ((base == 0 || base == 16) && s[0] == '0' && (s[1] == 'x' || s[1] == 'X') && isxdigit((unsigned char)s[2])) {
		s += 2;
		base = 16;
	} else if (base == 0) {
		base = (s[0] == '0' && s[1] != '\0') ? 8 : 10;
	}
	for (; *s; s++) {
		int digit = isdigit((unsigned char)*s) ? *s - '0' : isalpha((unsigned char)*s) ? tolower(*s) - 'a' + 10 : 99;

		if (digit >= (int)base)
			break;
		if (value > (~0ULL - digit) / base)
			return -ERANGE;
		value = value * base + digit;
		any = true;
	}
	if (!any || (*s == '\n' ? s[1] != '\0' : *s != '\0'))
		return -EINVAL;
	*res = value;
	return 0;
}

int kstrtoll(const char *s, unsigned int base, long long *res)
{
	unsigned long long magnitude;
	int rc;

	if (*s != '-')
		rc = kstrtoull(s, base, &magnitude);
	else
		rc = kstrtoull(s + 1, base, &magnitude);
	if (rc)
		return rc;
	if (*s == '-') {
		if (magnitude > 1ULL << 63)
			return -ERANGE;
		*res = -(long long)magnitude;
	} else {
		if (magnitude > (unsigned long long)LLONG_MAX)
			return -ERANGE;
		*res = magnitude;
	}
	return 0;
}

#define KSTRTO_UNSIGNED(name, type, max) \
int name(const char *s, unsigned int base, type *res) \
{ \
	unsigned long long wide; \
	int rc = kstrtoull(s, base, &wide); \
\
	if (rc) \
		return rc; \
	if (wide > (max)) \
		return -ERANGE; \
	*res = wide; \
	return 0; \
}

KSTRTO_UNSIGNED(kstrtoul, unsigned long, ULONG_MAX)
KSTRTO_UNSIGNED(kstrtouint, unsigned int, UINT_MAX)
KSTRTO_UNSIGNED(kstrtou32, u32, UINT_MAX)
KSTRTO_UNSIGNED(kstrtou16, u16, 0xffffULL)
KSTRTO_UNSIGNED(kstrtou8, u8, 0xffULL)

int kstrtoint(const char *s, unsigned int base, int *res)
{
	long long wide;
	int rc = kstrtoll(s, base, &wide);

	if (rc)
		return rc;
	if (wide < INT_MIN || wide > INT_MAX)
		return -ERANGE;
	*res = wide;
	return 0;
}

int kstrtobool(const char *s, bool *res)
{
	switch (s[0]) {
	case 'y': case 'Y': case '1':
		*res = true;
		return 0;
	case 'n': case 'N': case '0':
		*res = false;
		return 0;
	case 'o': case 'O':
		if (s[1] == 'n' || s[1] == 'N') {
			*res = true;
			return 0;
		}
		if (s[1] == 'f' || s[1] == 'F') {
			*res = false;
			return 0;
		}
		return -EINVAL;
	default:
		return -EINVAL;
	}
}
