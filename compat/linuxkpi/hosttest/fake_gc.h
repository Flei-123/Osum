/* SPDX-License-Identifier: GPL-2.0-only */
/* The generic GPU core of the host harness (fake_gc.c). */
#ifndef HOSTTEST_FAKE_GC_H
#define HOSTTEST_FAKE_GC_H

#include <osum/osum_if.h>

enum fake_gc_mode {
	FAKE_GC_ABSENT,		/* a kernel without a GPU core: every call is refused */
	FAKE_GC_ACCEPTS,
	FAKE_GC_REFUSES_BACKEND,	/* buffers work, but another driver already is the backend */
};

void fake_gc_reset(enum fake_gc_mode mode);
unsigned long long fake_gc_live_buffers(void);
int fake_gc_backend_registered(void);

#endif
