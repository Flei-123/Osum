/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_IO_64_NONATOMIC_LO_HI_H
#define LKPI_LINUX_IO_64_NONATOMIC_LO_HI_H
#include <linux/io.h>
/* x86_64 has native 64-bit MMIO; Linux's lo-hi helpers exist for 32-bit builds. */
#define lo_hi_readq(addr) readq(addr)
#define lo_hi_writeq(val, addr) writeq(val, addr)
#endif
