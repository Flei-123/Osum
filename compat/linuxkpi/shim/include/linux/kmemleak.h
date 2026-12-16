/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_KMEMLEAK_H
#define LKPI_LINUX_KMEMLEAK_H
/* The Linux header with CONFIG_DEBUG_KMEMLEAK off. */
#define kmemleak_alloc(ptr, size, min_count, gfp) do { } while (0)
#define kmemleak_free(ptr) do { } while (0)
#define kmemleak_not_leak(ptr) do { } while (0)
#define kmemleak_ignore(ptr) do { } while (0)
#define kmemleak_update_trace(ptr) do { } while (0)
#endif
