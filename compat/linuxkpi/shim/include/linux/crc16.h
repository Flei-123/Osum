/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_CRC16_H
#define LKPI_LINUX_CRC16_H
#include <linux/types.h>
u16 crc16(u16 crc, const u8 *buffer, size_t len);
extern u16 const crc16_table[256];
static inline u16 crc16_byte(u16 crc, const u8 data) { return (crc >> 8) ^ crc16_table[(crc & 0xff) ^ data]; }
#endif
