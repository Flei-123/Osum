// SPDX-License-Identifier: GPL-2.0-only
// Interface between the loader (osumrun.c) and the fake OrientOS kernel (emu.c, wm.c, bus.c).
#ifndef EMU_H
#define EMU_H

#include <stdint.h>

// Called once before chroot: reads the OSUMRUN_* environment and opens the output directory.
void emu_init(void);

// One trapped system call of the guest program; returns the value for rax (negative errno on failure).
long emu_syscall(long nr, long a0, long a1, long a2, long a3, long a4, long a5);

// Window server start-up (wm.c).
void wm_init(void);

// Window server (wm.c): returns 1 when the number belongs to it and fills *ret.
int wm_syscall(long nr, long a0, long a1, long a2, long a3, long a4, long *ret);

// Action bus and device calls (bus.c): returns 1 when handled.
int bus_syscall(long nr, long a0, long a1, long a2, long a3, long a4, long *ret);

// Diagnostics: OSUMRUN_TRACE=1 prints every emulated call.
extern int emu_trace;
void emu_log(const char *fmt, ...) __attribute__((format(printf, 1, 2)));

// Screen configuration read from the environment.
extern int emu_screen_w, emu_screen_h, emu_scale_pct;

#endif
