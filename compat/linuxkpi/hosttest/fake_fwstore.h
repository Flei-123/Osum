/* SPDX-License-Identifier: GPL-2.0-only */
/* The kernel's firmware store on the host: files of one directory (fake_fwstore.c). */
#ifndef HOSTTEST_FAKE_FWSTORE_H
#define HOSTTEST_FAKE_FWSTORE_H

/* 0 = this machine has no firmware store. */
void fake_fwstore_dir(const char *dir);

#endif
