// SPDX-License-Identifier: GPL-2.0-only
// sscanf for the drivers' debugfs/module-parameter parsing. Supported conversions: %d %i %u %x %o with the h/hh/l/ll
// length modifiers, %s, %c, %n, %% and a field width. Anything else ends the scan (the count so far is returned),
// so an unsupported format fails loudly in the driver's own length check instead of reading garbage.
#include <linux/ctype.h>
#include <linux/kernel.h>
#include <linux/kstrtox.h>
#include <linux/string.h>

struct scan_spec {
	int width;
	int length; /* -2 hh, -1 h, 0 int, 1 l, 2 ll */
	char conv;
};

static const char *parse_spec(const char *fmt, struct scan_spec *spec)
{
	spec->width = 0;
	spec->length = 0;
	while (isdigit((unsigned char)*fmt))
		spec->width = spec->width * 10 + (*fmt++ - '0');
	while (*fmt == 'h' || *fmt == 'l') {
		spec->length += (*fmt == 'h') ? -1 : 1;
		fmt++;
	}
	spec->conv = *fmt;
	return *fmt ? fmt + 1 : fmt;
}

static void store_int(void *dst, int length, unsigned long long value)
{
	switch (length) {
	case -2: *(u8 *)dst = value; break;
	case -1: *(u16 *)dst = value; break;
	case 0: *(u32 *)dst = value; break;
	case 1: *(unsigned long *)dst = value; break;
	default: *(unsigned long long *)dst = value; break;
	}
}

#define NUMBER_FIELD_MAX 32

/* A field width cuts the number off, so the digits are copied into a bounded buffer first. */
static const char *scan_number(const char *buf, const struct scan_spec *spec, void *dst, bool *matched)
{
	unsigned int base = spec->conv == 'x' ? 16 : spec->conv == 'o' ? 8 : spec->conv == 'i' ? 0 : 10;
	char field[NUMBER_FIELD_MAX + 1];
	bool negative = false;
	size_t length = 0;
	const char *digits = buf;
	char *end;
	unsigned long long value;

	if (*digits == '-' && (spec->conv == 'd' || spec->conv == 'i')) {
		negative = true;
		digits++;
	}
	while (digits[length] && !isspace((unsigned char)digits[length]) && length < NUMBER_FIELD_MAX
	       && (!spec->width || length + negative < (size_t)spec->width)) {
		field[length] = digits[length];
		length++;
	}
	field[length] = '\0';
	value = simple_strtoull(field, &end, base);
	if (end == field) {
		*matched = false;
		return buf;
	}
	store_int(dst, spec->length, negative ? -value : value);
	*matched = true;
	return digits + (end - field);
}

int vsscanf(const char *buf, const char *fmt, va_list args)
{
	int assigned = 0;
	const char *start = buf;

	while (*fmt) {
		struct scan_spec spec;
		bool matched = true;

		if (isspace((unsigned char)*fmt)) {
			while (isspace((unsigned char)*buf))
				buf++;
			fmt++;
			continue;
		}
		if (*fmt != '%') {
			if (*buf++ != *fmt++)
				return assigned;
			continue;
		}
		fmt = parse_spec(fmt + 1, &spec);
		if (spec.conv == '%') {
			if (*buf++ != '%')
				return assigned;
			continue;
		}
		if (spec.conv == 'n') {
			*va_arg(args, int *) = buf - start;
			continue;
		}
		if (spec.conv != 'c')
			while (isspace((unsigned char)*buf))
				buf++;
		if (!*buf)
			return assigned ? assigned : -1;
		switch (spec.conv) {
		case 'd': case 'i': case 'u': case 'x': case 'o':
			buf = scan_number(buf, &spec, va_arg(args, void *), &matched);
			break;
		case 's': {
			char *dst = va_arg(args, char *);
			int n = 0;

			while (*buf && !isspace((unsigned char)*buf) && (!spec.width || n < spec.width))
				dst[n++] = *buf++;
			dst[n] = '\0';
			break;
		}
		case 'c':
			*va_arg(args, char *) = *buf++;
			break;
		default:
			return assigned;
		}
		if (!matched)
			return assigned;
		assigned++;
	}
	return assigned;
}

int sscanf(const char *buf, const char *fmt, ...)
{
	va_list args;
	int count;

	va_start(args, fmt);
	count = vsscanf(buf, fmt, args);
	va_end(args);
	return count;
}
