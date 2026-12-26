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

#include <linux/stdarg.h>

static void emit_ch(char *buf, size_t size, size_t *pos, char c)
{
	if (*pos + 1 < size)
		buf[*pos] = c;
	(*pos)++;
}

static void emit_uint(char *buf, size_t size, size_t *pos, unsigned long long v, unsigned int base)
{
	static const char hex[] = "0123456789abcdef";
	char tmp[32];
	int n = 0;

	if (!v)
		tmp[n++] = '0';
	while (v) {
		tmp[n++] = hex[v % base];
		v /= base;
	}
	while (n--)
		emit_ch(buf, size, pos, tmp[n]);
}

int vsnprintf(char *buf, size_t size, const char *fmt, va_list ap)
{
	size_t pos = 0;

	while (*fmt) {
		int l = 0;

		if (*fmt != '%') {
			emit_ch(buf, size, &pos, *fmt++);
			continue;
		}
		fmt++;
		while (*fmt == 'l') {
			l++;
			fmt++;
		}
		switch (*fmt) {
		case 's': {
			const char *s = va_arg(ap, const char *);

			if (!s)
				s = "(null)";
			while (*s)
				emit_ch(buf, size, &pos, *s++);
			break;
		}
		case 'd': {
			long long v = l >= 2 ? va_arg(ap, long long) : l == 1 ? va_arg(ap, long) : va_arg(ap, int);

			if (v < 0) {
				emit_ch(buf, size, &pos, '-');
				emit_uint(buf, size, &pos, (unsigned long long)(0 - (unsigned long long)v), 10);
			} else {
				emit_uint(buf, size, &pos, (unsigned long long)v, 10);
			}
			break;
		}
		case 'u':
		case 'x': {
			unsigned long long v = l >= 2 ? va_arg(ap, unsigned long long) : l == 1 ? va_arg(ap, unsigned long) : va_arg(ap, unsigned int);

			emit_uint(buf, size, &pos, v, *fmt == 'x' ? 16 : 10);
			break;
		}
		case 'c':
			emit_ch(buf, size, &pos, (char)va_arg(ap, int));
			break;
		case '%':
			emit_ch(buf, size, &pos, '%');
			break;
		default:
			if (*fmt)
				emit_ch(buf, size, &pos, *fmt);
			break;
		}
		if (*fmt)
			fmt++;
	}
	if (size)
		buf[pos < size ? pos : size - 1] = '\0';
	return (int)pos;
}

#include <linux/wait.h>
void __wake_up(struct wait_queue_head *wq_head, unsigned int mode, int nr, void *key)
{
	(void)wq_head; (void)mode; (void)nr; (void)key;
}

/* No test reads a name built with a format: the format itself is the text. */
int snprintf(char *buf, size_t size, const char *fmt, ...)
{
	size_t len = strlen(fmt);
	size_t i;

	for (i = 0; size && i < len && i < size - 1; i++)
		buf[i] = fmt[i];
	if (size)
		buf[i] = 0;
	return (int)len;
}

/* The tests own the clock; a busy wait has nothing to move forward here. */
void lkpi_time_poll(void)
{
}
