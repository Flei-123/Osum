/* SPDX-License-Identifier: GPL-2.0-only
 * The task links under /proc/<pid>: PipeWire opens /proc/<pid>/root of every client. */
#define TNAME "procroot"
#include "t.h"
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/wait.h>

static void follows(const char *name, const char *fmt, int pid)
{
    char path[64];
    snprintf(path, sizeof path, fmt, pid);
    int fd = open(path, O_RDONLY | O_DIRECTORY);
    CHECK(name, fd >= 0, "open %s errno=%d", path, errno);
    if (fd >= 0)
        close(fd);
}

int main(void)
{
    char link[256] = {0};
    char path[64];
    ssize_t n = readlink("/proc/self/root", link, sizeof link - 1);
    CHECK("readlink_root", n == 1 && link[0] == '/', "n=%d got=%s", (int)n, link);

    int child = fork();
    if (child == 0) {
        pause();
        _exit(0);
    }
    follows("self_root", "/proc/self/root", 0);
    follows("own_pid_root", "/proc/%d/root", getpid());
    follows("child_root", "/proc/%d/root", child);
    follows("child_cwd", "/proc/%d/cwd", child);

    snprintf(path, sizeof path, "/proc/%d/root", child);
    int root = open(path, O_RDONLY | O_DIRECTORY);
    int fd = openat(root, ".flatpak-info", O_RDONLY);
    CHECK("missing_below_root", fd < 0 && errno == ENOENT, "fd=%d errno=%d", fd, errno);

    kill(child, SIGKILL);
    waitpid(child, 0, 0);
    return 0;
}
