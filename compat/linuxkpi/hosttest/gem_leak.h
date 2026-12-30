/* SPDX-License-Identifier: GPL-2.0-only */
/* Heap use of i915 over many client lifetimes (gem_leak.c). */
#ifndef HOSTTEST_GEM_LEAK_H
#define HOSTTEST_GEM_LEAK_H

/* Prints "harness: leak <scenario> ok|FAIL floor_first=.. floor_last=..". Needs a loaded i915 that serves /dev/dri (fake_files.h). */
void gem_leak_report(void (*out)(const char *text));

#endif
