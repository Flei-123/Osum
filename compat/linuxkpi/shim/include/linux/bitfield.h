/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_BITFIELD_H
#define LKPI_LINUX_BITFIELD_H
#include <linux/bitops.h>
#define __bf_shf(x) (__builtin_ffsll(x) - 1)
#define FIELD_PREP(mask, val) ((__typeof__(mask))(((u64)(val) << __bf_shf(mask)) & (mask)))
#define FIELD_GET(mask, reg) ((__typeof__(mask))(((reg) & (mask)) >> __bf_shf(mask)))
#define FIELD_PREP_CONST(mask, val) FIELD_PREP(mask, val)
#define FIELD_FIT(mask, val) (!((((u64)(val)) << __bf_shf(mask)) & ~(u64)(mask)))
#define FIELD_MAX(mask) ((__typeof__(mask))((mask) >> __bf_shf(mask)))
#define u8_encode_bits(v, field) ((u8)FIELD_PREP(field, v))
#define u8_get_bits(v, field) ((u8)FIELD_GET(field, v))
#define u16_encode_bits(v, field) ((u16)FIELD_PREP(field, v))
#define u16_get_bits(v, field) ((u16)FIELD_GET(field, v))
#define u32_encode_bits(v, field) ((u32)FIELD_PREP(field, v))
#define u32_get_bits(v, field) ((u32)FIELD_GET(field, v))
#define le16_encode_bits(v, field) cpu_to_le16(FIELD_PREP(field, v))
#define le16_get_bits(v, field) FIELD_GET(field, le16_to_cpu(v))
#define le32_encode_bits(v, field) cpu_to_le32(FIELD_PREP(field, v))
#define le32_get_bits(v, field) FIELD_GET(field, le32_to_cpu(v))
#define u8_replace_bits(old, val, field) ((u8)(((old) & ~(field)) | FIELD_PREP(field, val)))
#define u16_replace_bits(old, val, field) ((u16)(((old) & ~(field)) | FIELD_PREP(field, val)))
#define u32_replace_bits(old, val, field) ((u32)(((old) & ~(field)) | FIELD_PREP(field, val)))
#define u8p_replace_bits(p, val, field) do { *(p) = u8_replace_bits(*(p), val, field); } while (0)
#define u16p_replace_bits(p, val, field) do { *(p) = u16_replace_bits(*(p), val, field); } while (0)
#define u32p_replace_bits(p, val, field) do { *(p) = u32_replace_bits(*(p), val, field); } while (0)
#define u64_encode_bits(v, field) ((u64)FIELD_PREP(field, v))
#define u64_get_bits(v, field) ((u64)FIELD_GET(field, v))
#define le64_get_bits(v, field) FIELD_GET(field, le64_to_cpu(v))
#define le16p_replace_bits(p, val, field) \
	do { *(p) = cpu_to_le16((le16_to_cpu(*(p)) & ~(field)) | FIELD_PREP(field, val)); } while (0)
#define le32p_replace_bits(p, val, field) \
	do { *(p) = cpu_to_le32((le32_to_cpu(*(p)) & ~(field)) | FIELD_PREP(field, val)); } while (0)
#endif
