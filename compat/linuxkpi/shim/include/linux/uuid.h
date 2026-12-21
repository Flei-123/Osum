/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_UUID_H
#define LKPI_LINUX_UUID_H
#include <linux/types.h>
#define UUID_SIZE 16
#define UUID_STRING_LEN 36
#define GUID_INIT(a, b, c, d0, d1, d2, d3, d4, d5, d6, d7) \
	((guid_t){{ (a) & 0xff, ((a) >> 8) & 0xff, ((a) >> 16) & 0xff, ((a) >> 24) & 0xff, \
		    (b) & 0xff, ((b) >> 8) & 0xff, (c) & 0xff, ((c) >> 8) & 0xff, \
		    (d0), (d1), (d2), (d3), (d4), (d5), (d6), (d7) }})

/* Random version 4 GUID (drmrt/strlib.c). */
void guid_gen(guid_t *lu);
static inline void guid_copy(guid_t *dst, const guid_t *src) { __builtin_memcpy(dst, src, sizeof(guid_t)); }
static inline bool guid_equal(const guid_t *a, const guid_t *b) { return __builtin_memcmp(a, b, sizeof(guid_t)) == 0; }
static inline bool guid_is_null(const guid_t *guid)
{
	unsigned int i;

	for (i = 0; i < sizeof(guid->b); i++)
		if (guid->b[i])
			return false;
	return true;
}
static inline void import_guid(guid_t *dst, const __u8 *src) { __builtin_memcpy(dst, src, sizeof(guid_t)); }
static inline void export_guid(__u8 *dst, const guid_t *src) { __builtin_memcpy(dst, src, sizeof(guid_t)); }

/* "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx": dashes at 8, 13, 18, 23, hex digits elsewhere. */
static inline bool uuid_is_valid(const char *uuid)
{
	unsigned int i;

	for (i = 0; i < UUID_STRING_LEN; i++) {
		bool dash = i == 8 || i == 13 || i == 18 || i == 23;
		char c = uuid[i];

		if (dash ? c != '-' : !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')))
			return false;
	}
	return uuid[UUID_STRING_LEN] == '\0';
}
#endif
