/* SPDX-License-Identifier: GPL-2.0-only */
/* The output sink of the formatter, shared by printk.c and printk_pointer.c. */
#ifndef LKPI_PRINTK_FORMAT_H
#define LKPI_PRINTK_FORMAT_H

#include "lkpi.h"

struct sink {
	char *buf;
	size_t size;
	size_t pos;
};

struct spec {
	bool left;
	bool zero;
	bool alt;
	int width;
	int precision;
	int wide;
};

void lkpi_put_char(struct sink *s, char c);
void lkpi_put_number(struct sink *s, u64 value, bool negative, unsigned int base, bool upper, const struct spec *sp);
void lkpi_put_string(struct sink *s, const char *text, const struct spec *sp);
void lkpi_format(struct sink *s, const char *fmt, va_list *ap);
/* The argument behind "%p": *fmt stands on the 'p' and is left on the last letter of the extension. */
void lkpi_put_pointer(struct sink *s, const char **fmt, va_list *ap, const struct spec *sp);

#endif
