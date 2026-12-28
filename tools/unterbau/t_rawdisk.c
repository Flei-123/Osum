/* SPDX-License-Identifier: GPL-2.0-only
 * The disk nodes hand out raw sectors, past every file permission on the volume: root only. */
#define TNAME "rawdisk"
#include "t.h"
#include <fcntl.h>
#include <grp.h>
#include <sys/stat.h>
#include <sys/wait.h>

#define TEST_UID 1000

static const char *const DISKS[] = {"/dev/hda", "/dev/hdb", "/dev/sda", "/dev/nvme0", "/dev/usb0", "/dev/ram0"};
#define DISK_COUNT (sizeof DISKS / sizeof DISKS[0])

static int open_refused(const char *path, int flags)
{
    errno = 0;
    int fd = open(path, flags);
    if (fd < 0)
        return errno == EACCES;
    close(fd);
    return 0;
}

static void as_user(void)
{
    int nodes = 0, readable = 0, writable = 0, loose = 0;
    for (unsigned i = 0; i < DISK_COUNT; i++) {
        struct stat st;
        if (stat(DISKS[i], &st) != 0)
            continue;
        nodes++;
        loose += (st.st_mode & 0777) != 0660;
        readable += !open_refused(DISKS[i], O_RDONLY);
        writable += !open_refused(DISKS[i], O_WRONLY);
    }
    CHECK("disk_nodes_present", nodes > 0, "no disk node at all");
    CHECK("user_read_refused", readable == 0, "%d of %d disks readable as uid %d", readable, nodes, TEST_UID);
    CHECK("user_write_refused", writable == 0, "%d of %d disks writable as uid %d", writable, nodes, TEST_UID);
    CHECK("node_mode_0660", loose == 0, "%d of %d nodes have another mode", loose, nodes);
}

int main(void)
{
    unsigned char sector[512];
    int fd = open("/dev/hda", O_RDONLY);
    CHECK("root_reads", fd >= 0 && read(fd, sector, sizeof sector) == sizeof sector, "fd %d errno %d", fd, errno);
    if (fd >= 0)
        close(fd);
    pid_t p = fork();
    if (p == 0) {
        setgroups(0, NULL);
        if (setgid(TEST_UID) != 0 || setuid(TEST_UID) != 0)
            FAIL("setup", "cannot drop to uid %d, errno %d", TEST_UID, errno);
        else
            as_user();
        _exit(0);
    }
    waitpid(p, NULL, 0);
    return 0;
}
