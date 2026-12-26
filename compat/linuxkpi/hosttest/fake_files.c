// SPDX-License-Identifier: GPL-2.0-only
// The kernel's /dev/dri routing on the host: registration, user copies and the descriptors of one process.
#include <osum/osum_if.h>
#include "fake_files.h"

typedef unsigned long long u64;
typedef long long s64;
typedef s64 (*file_op)(u64 code, u64 file, u64 a, u64 b, u64 c);

#define MAX_FDS 16
#define FIRST_FD 3
#define EBADF_NEG (-9LL)
#define ENFILE_NEG (-23LL)
#define UACCESS_COPIED 0ULL
#define UACCESS_NO_CALL 2ULL
#define RESERVED 1ULL

static int enabled;
/* A system call of the process is being served: only then are its memory and descriptors reachable. */
static int in_call;
static file_op serve;
static u64 fds[MAX_FDS];

void fake_files_enable(int on)
{
	enabled = on;
}

int fake_files_served(void)
{
	return serve != 0;
}

u64 k_drm_files_register(const struct osum_drm_files *ops)
{
	if (!enabled || serve)
		return 0;
	serve = (file_op)ops->op;
	return 1;
}

void k_drm_files_unregister(u64 tag)
{
	(void)tag;
	serve = 0;
}

s64 fake_files_call(u64 code, u64 file, u64 a, u64 b, u64 c)
{
	s64 result;

	in_call = 1;
	result = serve(code, file, a, b, c);
	in_call = 0;
	return result;
}

u64 k_drm_uaccess(u64 to, u64 from, u64 n, u64 to_user)
{
	u64 i;

	(void)to_user;
	if (!in_call)
		return UACCESS_NO_CALL;
	for (i = 0; i < n; i++)
		((volatile unsigned char *)to)[i] = ((const unsigned char *)from)[i];
	return UACCESS_COPIED;
}

static u64 reserve_fd(void)
{
	int fd;

	for (fd = FIRST_FD; fd < MAX_FDS; fd++) {
		if (!fds[fd]) {
			fds[fd] = RESERVED;
			return (u64)fd;
		}
	}
	return (u64)ENFILE_NEG;
}

u64 k_drm_fd(u64 op, u64 a, u64 b)
{
	if (op == OSUM_DRM_FD_IN_USER)
		return (u64)in_call;
	if (op == OSUM_DRM_FD_RESERVE)
		return reserve_fd();
	if (a >= MAX_FDS)
		return op == OSUM_DRM_FD_TOKEN ? 0 : (u64)EBADF_NEG;
	if (op == OSUM_DRM_FD_TOKEN)
		return fake_files_of((int)a);
	fds[a] = op == OSUM_DRM_FD_BIND ? b : 0;
	return 0;
}

u64 fake_files_of(int fd)
{
	if (fd < 0 || fd >= MAX_FDS || fds[fd] == RESERVED)
		return 0;
	return fds[fd];
}

void fake_files_close(int fd)
{
	u64 file = fake_files_of(fd);

	if (!file)
		return;
	fds[fd] = 0;
	(void)fake_files_call(OSUM_DRMF_RELEASE, file, 0, 0, 0);
}

int fake_files_open_count(void)
{
	int n = 0;
	int fd;

	for (fd = 0; fd < MAX_FDS; fd++)
		n += fds[fd] != 0;
	return n;
}
