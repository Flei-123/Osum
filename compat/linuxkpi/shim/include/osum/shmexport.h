/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * OSum extension of the module's DRM files: a shared-memory object (memfd, wl_shm pool, window surface) as a dma-buf,
 * so a GPU reads a window's pixels where the client painted them (drmrt/shm_export.c). The kernel keeps owning the pages.
 * Plain integer types only: ring 3 programs include this header too.
 */
#ifndef OSUM_SHMEXPORT_H
#define OSUM_SHMEXPORT_H

struct osum_shm_export {
	int shm_fd;        /* in: a writable shared-memory descriptor of the caller */
	int dmabuf_fd;     /* out: close-on-exec dma-buf over the object's current pages */
	unsigned int flags; /* in: 0 */
	unsigned int pad;
};

/* _IOWR('O', 1, struct osum_shm_export); type 'O' stays clear of the DRM core's 'd'. */
#define OSUM_IOCTL_SHM_EXPORT 0xC0104F01U

#ifdef __KERNEL__
long lkpi_shm_export_ioctl(void *arg);
#endif

#endif
