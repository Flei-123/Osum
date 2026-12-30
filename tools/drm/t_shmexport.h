/* SPDX-License-Identifier: GPL-2.0-only
 * Part of t_drmfiles.c: a shared-memory object (what a window surface is) exported as a dma-buf through the driver's
 * node (compat/linuxkpi/shim/drmrt/shm_export.c). */
#include <sys/syscall.h>
#include "../../compat/linuxkpi/shim/include/osum/shmexport.h"

#define SHM_PAGES 16u
#define SHM_BYTES (SHM_PAGES * PAGE_BYTES)
#define ADD_SEALS 1033
#define SEAL_WRITE_BIT 8
#define ALLOW_SEALING 2u

static int shm_export(int fd, int shm, unsigned flags, int *dmabuf)
{
    struct osum_shm_export request = { .shm_fd = shm, .dmabuf_fd = -1, .flags = flags };
    int rc = ioctl(fd, OSUM_IOCTL_SHM_EXPORT, &request);
    *dmabuf = rc ? -1 : request.dmabuf_fd;
    return rc;
}

/* Every page carries its own number, so a wrong or repeated frame shows. */
static int pages_match(const uint32_t *map, uint32_t base)
{
    for (unsigned p = 0; p < SHM_PAGES; p++)
        if (map[p * PAGE_BYTES / 4] != base + p)
            return 0;
    return 1;
}

static void number_pages(uint32_t *map, uint32_t base)
{
    for (unsigned p = 0; p < SHM_PAGES; p++)
        map[p * PAGE_BYTES / 4] = base + p;
}

static void check_shm_refusals(int fd)
{
    int dmabuf, pipes[2] = { -1, -1 };
    int shm = (int)syscall(SYS_memfd_create, "refused", ALLOW_SEALING);
    int empty = shm_export(fd, shm, 0, &dmabuf);
    CHECK("shm_export_empty_refused", empty != 0 && errno == EINVAL, "rc=%d errno=%d", empty, errno);
    ftruncate(shm, SHM_BYTES);
    int flags = shm_export(fd, shm, 1, &dmabuf);
    CHECK("shm_export_flags_refused", flags != 0 && errno == EINVAL, "rc=%d errno=%d", flags, errno);
    if (pipe(pipes) == 0) {
        int other = shm_export(fd, pipes[0], 0, &dmabuf);
        CHECK("shm_export_pipe_refused", other != 0 && errno == EINVAL, "rc=%d errno=%d", other, errno);
        close(pipes[0]);
        close(pipes[1]);
    }
    fcntl(shm, ADD_SEALS, SEAL_WRITE_BIT);
    int sealed = shm_export(fd, shm, 0, &dmabuf);
    CHECK("shm_export_write_sealed_refused", sealed != 0 && errno == EPERM, "rc=%d errno=%d", sealed, errno);
    close(shm);
}

static void check_shm_export(int fd)
{
    check_shm_refusals(fd);
    int dmabuf = -1, shm = (int)syscall(SYS_memfd_create, "surface", ALLOW_SEALING);
    ftruncate(shm, SHM_BYTES);
    uint32_t *window = mmap(0, SHM_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, shm, 0);
    if (window == MAP_FAILED) {
        CHECK("shm_export_scattered_pages", 0, "mmap errno=%d", errno);
        return;
    }
    number_pages(window, SHARE_VALUE);
    int rc = shm_export(fd, shm, 0, &dmabuf);
    off_t size = lseek(dmabuf, 0, SEEK_END);
    CHECK("shm_export_dmabuf", rc == 0 && dmabuf >= 0 && size == SHM_BYTES && (fcntl(dmabuf, F_GETFD) & FD_CLOEXEC),
          "rc=%d fd=%d size=%lld errno=%d", rc, dmabuf, (long long)size, errno);
    uint32_t *device = mmap(0, SHM_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, dmabuf, 0);
    CHECK("shm_export_scattered_pages", device != MAP_FAILED && pages_match(device, SHARE_VALUE), "map=%p errno=%d",
          (void *)device, errno);
    if (device == MAP_FAILED)
        return;
    number_pages(device, SHARE_VALUE + SHM_PAGES);
    CHECK("shm_export_writes_back", pages_match(window, SHARE_VALUE + SHM_PAGES), "first=%x", window[0]);
    munmap(window, SHM_BYTES);
    int busy = fcntl(shm, ADD_SEALS, SEAL_WRITE_BIT);
    CHECK("shm_export_blocks_write_seal", busy != 0 && errno == EBUSY, "rc=%d errno=%d", busy, errno);
    close(shm);
    CHECK("shm_export_outlives_descriptor", pages_match(device, SHARE_VALUE + SHM_PAGES), "first=%x", device[0]);
    munmap(device, SHM_BYTES);
    close(dmabuf);
}
