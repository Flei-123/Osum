/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_ZLIB_H
#define LKPI_LINUX_ZLIB_H
#include <linux/types.h>
/* Only the error-state compression of the GPU crash dump needs zlib, and the shim skips that dump. */
struct z_stream_s;
#endif
