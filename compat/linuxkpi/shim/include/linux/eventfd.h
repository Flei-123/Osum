/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_EVENTFD_H
#define LKPI_LINUX_EVENTFD_H
#include <linux/err.h>
struct eventfd_ctx;
/* A module cannot reach the eventfd of a process yet, so binding one fails up front and nothing is ever signalled. */
static inline struct eventfd_ctx *eventfd_ctx_fdget(int fd) { (void)fd; return ERR_PTR(-ENOSYS); }
static inline void eventfd_ctx_put(struct eventfd_ctx *ctx) { (void)ctx; }
static inline void eventfd_signal(struct eventfd_ctx *ctx) { (void)ctx; }
#endif
