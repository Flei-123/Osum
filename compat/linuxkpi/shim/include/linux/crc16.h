/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_CRC16_H
#define LKPI_LINUX_CRC16_H
#include <linux/types.h>
u16 crc16(u16 crc, const u8 *buffer, size_t len);
#endif
