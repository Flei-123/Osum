// SPDX-License-Identifier: GPL-2.0-only
// LD_PRELOAD for QEMU: makes the disk behind the emulated stick slow while a flag file exists.
//   $SLOWDISK_DIR/io     every read and write takes $SLOWDISK_IO_S seconds
//   $SLOWDISK_DIR/flush  every cache flush takes $SLOWDISK_FLUSH_S seconds
// A QEMU throttle cannot do this: QEMU waits for a throttled request when the guest cancels it and freezes the
// guest CPU for minutes, here the wait is as long as one request.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/uio.h>
#include <unistd.h>

static void delay_if(const char *flag, const char *seconds) {
    const char *dir = getenv("SLOWDISK_DIR");
    const char *wait = getenv(seconds);
    char path[512];
    if (!dir || !wait) return;
    snprintf(path, sizeof path, "%s/%s", dir, flag);
    if (access(path, F_OK) == 0) sleep((unsigned)atoi(wait));
}

#define SLOW_VECTOR_IO(name)                                                      \
    ssize_t name(int fd, const struct iovec *iov, int count, off64_t offset) {    \
        ssize_t (*real)(int, const struct iovec *, int, off64_t) = dlsym(RTLD_NEXT, #name); \
        delay_if("io", "SLOWDISK_IO_S");                                          \
        return real(fd, iov, count, offset);                                      \
    }

SLOW_VECTOR_IO(preadv64)
SLOW_VECTOR_IO(pwritev64)

ssize_t pread64(int fd, void *buf, size_t count, off64_t offset) {
    ssize_t (*real)(int, void *, size_t, off64_t) = dlsym(RTLD_NEXT, "pread64");
    delay_if("io", "SLOWDISK_IO_S");
    return real(fd, buf, count, offset);
}

ssize_t pwrite64(int fd, const void *buf, size_t count, off64_t offset) {
    ssize_t (*real)(int, const void *, size_t, off64_t) = dlsym(RTLD_NEXT, "pwrite64");
    delay_if("io", "SLOWDISK_IO_S");
    return real(fd, buf, count, offset);
}

int fdatasync(int fd) {
    int (*real)(int) = dlsym(RTLD_NEXT, "fdatasync");
    delay_if("flush", "SLOWDISK_FLUSH_S");
    return real(fd);
}
