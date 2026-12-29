// SPDX-License-Identifier: GPL-2.0-only
// Scripted pointer of the fake window server (pointer.c).
#ifndef POINTER_H
#define POINTER_H

#include <stdint.h>

// Reads OSUMRUN_POINTER and OSUMRUN_POINTER_MS.
void pointer_init(void);

// True while the script has steps left: the picture waits for them.
int pointer_pending(void);

// The next step as a WM_EVENT record (type, x << 32 | y << 16 | buttons); 0 when none is due yet.
int pointer_next(uint64_t now_ms, uint64_t event[2]);

#endif
