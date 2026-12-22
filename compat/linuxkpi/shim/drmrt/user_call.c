// SPDX-License-Identifier: GPL-2.0-only
// The kernel side of a module ioctl (kernel/gfx/drm/modfile/moduser.fi): copies to and from the calling process are checked
// against that process, and descriptors are the process's own.
#include <osum/osum_if.h>
#include <osum/usercall.h>

int lkpi_user_copy(void *to, const void *from, unsigned long n, int to_user)
{
	return (int)k_drm_uaccess((unsigned long long)to, (unsigned long long)from, n, (unsigned long long)to_user);
}

int lkpi_user_context(void)
{
	return k_drm_fd(OSUM_DRM_FD_IN_USER, 0, 0) == 1;
}

int lkpi_user_fd_reserve(unsigned int flags)
{
	return (int)(long long)k_drm_fd(OSUM_DRM_FD_RESERVE, flags, 0);
}

int lkpi_user_fd_bind(unsigned int fd, void *file)
{
	return (int)(long long)k_drm_fd(OSUM_DRM_FD_BIND, fd, (unsigned long long)file);
}

void lkpi_user_fd_drop(unsigned int fd)
{
	(void)k_drm_fd(OSUM_DRM_FD_DROP, fd, 0);
}

void *lkpi_user_fd_file(unsigned int fd)
{
	return (void *)k_drm_fd(OSUM_DRM_FD_TOKEN, fd, 0);
}
