/* SPDX-License-Identifier: GPL-2.0-only */
/* Buffers of i915 as a client uses them, through the module's file entry (gem_paths.c). */
#ifndef HOSTTEST_GEM_PATHS_H
#define HOSTTEST_GEM_PATHS_H

/* Prints one "harness: gem <check> ok|FAIL" line per check. Needs a loaded i915 that serves /dev/dri (fake_files.h). */
void gem_paths_report(void (*out)(const char *text));

#endif
