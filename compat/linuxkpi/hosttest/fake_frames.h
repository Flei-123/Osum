/* SPDX-License-Identifier: GPL-2.0-only */
/* The kernel's frame allocator and page windows on the host (fake_frames.c): k_frames, k_frames_free, k_vmap, k_vunmap. */
#ifndef HOSTTEST_FAKE_FRAMES_H
#define HOSTTEST_FAKE_FRAMES_H

/* An empty pool; 0 when the host refuses the memory. */
int fake_frames_reset(void);
/* Frames the module still owns, windows it has not unmapped, and calls the kernel would have refused. */
unsigned long long fake_frames_open(void);
unsigned long long fake_frames_windows(void);
unsigned long long fake_frames_denied(void);

#endif
