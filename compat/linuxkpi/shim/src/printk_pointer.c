// SPDX-License-Identifier: GPL-2.0-only
// The "%p" extensions Linux drivers log with. An extension that is not known prints the address and leaves its letters
// in the text, so anything a diagnosis depends on is listed here.
#include "printk_format.h"
#include <linux/err.h>
#include <linux/io.h>

/* As in Linux, a longer dump needs a loop at the caller. */
#define HEX_DUMP_MAX 64
#define ADDRESS_DIGITS 18

static const struct spec plain = { false, false, false, 0, -1, 0 };
static const struct spec two_digits = { false, true, false, 2, -1, 0 };
static const struct spec address = { false, true, true, ADDRESS_DIGITS, -1, 0 };

static void put_text(struct sink *s, const char *text)
{
	lkpi_put_string(s, text, &plain);
}

static void put_address(struct sink *s, u64 value)
{
	if (value)
		lkpi_put_number(s, value, false, 16, false, &address);
	else
		put_text(s, "0x0000000000000000");
}

static void put_bytes(struct sink *s, const u8 *bytes, int count, char separator)
{
	int i;

	if (!bytes) {
		put_text(s, "(null)");
		return;
	}
	for (i = 0; i < count; i++) {
		if (i && separator)
			lkpi_put_char(s, separator);
		lkpi_put_number(s, bytes[i], false, 16, false, &two_digits);
	}
}

static void put_hex_dump(struct sink *s, const char **fmt, va_list *ap, const struct spec *sp)
{
	char style = (*fmt)[2];
	char separator = style == 'N' ? 0 : style == 'D' ? '-' : style == 'C' ? ':' : ' ';
	int count = sp->width > 0 ? sp->width : 1;

	*fmt += style == 'N' || style == 'D' || style == 'C' ? 2 : 1;
	put_bytes(s, va_arg(*ap, const u8 *), count < HEX_DUMP_MAX ? count : HEX_DUMP_MAX, separator);
}

static void put_ipv4(struct sink *s, const u8 *ip)
{
	int i;

	for (i = 0; i < 4; i++) {
		if (i)
			lkpi_put_char(s, '.');
		lkpi_put_number(s, ip[i], false, 10, false, &plain);
	}
}

static void put_resource(struct sink *s, const struct resource *res)
{
	if (!res) {
		put_text(s, "(null)");
		return;
	}
	put_text(s, res->flags & IORESOURCE_IO ? "[io " : "[mem ");
	put_address(s, res->start);
	lkpi_put_char(s, '-');
	put_address(s, res->end);
	lkpi_put_char(s, ']');
}

static void put_va_format(struct sink *s, const struct va_format *vf)
{
	va_list inner;

	if (!vf || !vf->fmt || !vf->va)
		return;
	va_copy(inner, *vf->va);
	lkpi_format(s, vf->fmt, &inner);
	va_end(inner);
}

/* "%pa", "%pad", "%pap": the argument points at a phys_addr_t or dma_addr_t. */
static void put_address_value(struct sink *s, const char **fmt, va_list *ap)
{
	const u64 *value;

	*fmt += (*fmt)[2] == 'd' || (*fmt)[2] == 'p' ? 2 : 1;
	value = va_arg(*ap, const u64 *);
	if (value)
		put_address(s, *value);
	else
		put_text(s, "(null)");
}

static void put_plain_pointer(struct sink *s, const void *pointer, const struct spec *sp)
{
	struct spec hex = *sp;

	hex.alt = true;
	lkpi_put_number(s, (u64)pointer, false, 16, false, &hex);
}

static void put_error_pointer(struct sink *s, const void *pointer, const struct spec *sp)
{
	long error = (long)pointer;

	if (IS_ERR(pointer))
		lkpi_put_number(s, -(u64)error, true, 10, false, &plain);
	else
		put_plain_pointer(s, pointer, sp);
}

void lkpi_put_pointer(struct sink *s, const char **fmt, va_list *ap, const struct spec *sp)
{
	char next = (*fmt)[1];

	if (next == 'a') {
		put_address_value(s, fmt, ap);
		return;
	}
	if (next == 'h') {
		put_hex_dump(s, fmt, ap, sp);
		return;
	}
	if (next == 'I' && (*fmt)[2] == '4') {
		*fmt += 2;
		put_ipv4(s, va_arg(*ap, const u8 *));
		return;
	}
	switch (next) {
	case 'V':
		(*fmt)++;
		put_va_format(s, va_arg(*ap, const struct va_format *));
		return;
	case 'M':
		(*fmt)++;
		put_bytes(s, va_arg(*ap, const u8 *), 6, ':');
		return;
	case 'R':
	case 'r':
		(*fmt)++;
		put_resource(s, va_arg(*ap, const struct resource *));
		return;
	case 'e':
		(*fmt)++;
		put_error_pointer(s, va_arg(*ap, const void *), sp);
		return;
	case 's':
	case 'S':
	case 'B':
	case 'K':
		(*fmt)++;
		break;
	}
	put_plain_pointer(s, va_arg(*ap, void *), sp);
}
