/* SPDX-License-Identifier: GPL-2.0-only */
/* The kernel's /dev/dri routing on the host (fake_files.c): one process with a descriptor table calls into the module. */
#ifndef HOSTTEST_FAKE_FILES_H
#define HOSTTEST_FAKE_FILES_H

/* Off (the default): the kernel refuses to route /dev/dri, as on a machine where another driver serves it. */
void fake_files_enable(int on);
/* 1 while a driver serves the nodes. */
int fake_files_served(void);
/* A call of the process: code = OSUM_DRMF_*, `file` a struct file (or a mapping cookie). */
long long fake_files_call(unsigned long long code, unsigned long long file, unsigned long long a, unsigned long long b,
			  unsigned long long c);
/* The struct file behind a descriptor, 0 when it is not open; close drops the descriptor and its file. */
unsigned long long fake_files_of(int fd);
void fake_files_close(int fd);
int fake_files_open_count(void);

#endif
