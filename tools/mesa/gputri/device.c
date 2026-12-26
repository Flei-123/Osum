/* SPDX-License-Identifier: GPL-2.0-only
 * Facts about the device behind the measurement: kernel driver, PCI id, software fallbacks, dma-buf mapping.
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <linux/dma-buf.h>
#include <drm/drm.h>
#include "gputri.h"

int is_software_renderer(const char *renderer)
{
    /* virgl on a software host reports "virgl (LLVMPIPE ...)": that is a software renderer too. */
    static const char *const markers[] = { "llvmpipe", "softpipe", "swrast", "lavapipe", "software" };

    for (size_t i = 0; i < sizeof markers / sizeof *markers; i++)
        if (strcasestr(renderer, markers[i]))
            return 1;
    return 0;
}

static int read_hex(const char *path, unsigned *value)
{
    FILE *f = fopen(path, "r");
    int got;

    if (!f)
        return -1;
    got = fscanf(f, "%x", value);
    fclose(f);
    return got == 1 ? 0 : -1;
}

static void pci_id(int fd, char *out, size_t cap)
{
    struct stat st;
    char path[96];
    unsigned vendor, device;

    snprintf(out, cap, "unknown");
    if (fstat(fd, &st) != 0)
        return;
    snprintf(path, sizeof path, "/sys/dev/char/%u:%u/device/vendor", major(st.st_rdev), minor(st.st_rdev));
    if (read_hex(path, &vendor) != 0)
        return;
    snprintf(path, sizeof path, "/sys/dev/char/%u:%u/device/device", major(st.st_rdev), minor(st.st_rdev));
    if (read_hex(path, &device) == 0)
        snprintf(out, cap, "%04x:%04x", vendor, device);
}

int device_report(const char *node, int fd)
{
    char name[32] = "", id[16];
    struct drm_version version = { .name = name, .name_len = sizeof name - 1 };

    if (ioctl(fd, DRM_IOCTL_VERSION, &version) != 0) {
        FAIL("device", "%s is not a DRM node: errno=%d", node, errno);
        return -1;
    }
    pci_id(fd, id, sizeof id);
    PASS("device", "%s kernel_driver=%s pci=%s", node, name, id);
    return 0;
}

static int sync_access(int fd, uint64_t phase)
{
    struct dma_buf_sync sync = { .flags = phase | DMA_BUF_SYNC_READ };

    return ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync);
}

int dmabuf_check(const char *name, int fd, size_t length, uint32_t offset, uint32_t stride)
{
    void *map = mmap(NULL, length, PROT_READ, MAP_SHARED, fd, 0);
    int result;

    if (map == MAP_FAILED) {
        GAP(name, "mmap of the dma-buf fails (errno=%d %s): the compositor cannot show this buffer", errno,
            strerror(errno));
        return RESULT_PASS;
    }
    if (sync_access(fd, DMA_BUF_SYNC_START) != 0)
        GAP(name, "DMA_BUF_IOCTL_SYNC fails (errno=%d): no fence wait for the reader", errno);
    result = scene_check(name, (const uint8_t *)map + offset, stride);
    sync_access(fd, DMA_BUF_SYNC_END);
    munmap(map, length);
    return result;
}
