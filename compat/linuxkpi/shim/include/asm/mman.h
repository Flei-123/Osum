/* SPDX-License-Identifier: GPL-2.0-only */
/* Forwarder: mmap flag constants are user ABI. */
#include <linux/mm.h>
#if __has_include(<asm-generic/mman.h>)
#include <asm-generic/mman.h>
#endif
