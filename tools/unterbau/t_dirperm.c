/* SPDX-License-Identifier: GPL-2.0-only
 * A normal user may write through the descriptor that created a read-only file (git objects are made with 0444), and
 * may not add, remove or rename entries of a directory without write permission. */
#define TNAME "dirperm"
#include "t.h"
#include <fcntl.h>
#include <grp.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/wait.h>

#define TEST_UID 1000
#define DIR_OWN "/tmp/dirperm"
#define DIR_LOCKED "/tmp/dirperm/locked"
#define VICTIM DIR_LOCKED "/victim"
#define VICTIM_DIR DIR_LOCKED "/vdir"
#define RO_FILE DIR_OWN "/object"

#define REFUSED(name, call) do { errno = 0; int r = (call); CHECK(name, r < 0 && errno == EACCES, "ret %d errno %d", r, errno); } while (0)

/* create/mkdir/unlink/rmdir/rename are not in accept.txt yet: the VFS paths skip the parent check (roadmap). */
static void locked_dir_stays_unchanged(void)
{
    REFUSED("create_refused", open(DIR_LOCKED "/new", O_CREAT | O_WRONLY, 0644));
    REFUSED("mkdir_refused", mkdir(DIR_LOCKED "/newdir", 0755));
    REFUSED("symlink_refused", symlink("x", DIR_LOCKED "/sym"));
    REFUSED("hardlink_refused", link(RO_FILE, DIR_LOCKED "/hard"));
    REFUSED("mkfifo_refused", mkfifo(DIR_LOCKED "/pipe", 0644));
    REFUSED("unlink_refused", unlink(VICTIM));
    REFUSED("rmdir_refused", rmdir(VICTIM_DIR));
    REFUSED("rename_out_refused", rename(VICTIM, DIR_OWN "/stolen"));
    REFUSED("rename_in_refused", rename(RO_FILE, DIR_LOCKED "/moved"));
}

static void as_user(void)
{
    int fd = open(RO_FILE, O_CREAT | O_EXCL | O_RDWR, 0444);
    CHECK("create_readonly_rdwr", fd >= 0, "errno %d", errno);
    CHECK("write_through_creator_fd", fd >= 0 && write(fd, "data", 4) == 4, "errno %d", errno);
    if (fd >= 0)
        close(fd);
    errno = 0;
    fd = open(RO_FILE, O_RDWR);
    CHECK("reopen_readonly_refused", fd < 0 && errno == EACCES, "fd %d errno %d", fd, errno);
    locked_dir_stays_unchanged();
}

int main(void)
{
    unlink(RO_FILE);
    mkdir("/tmp", 0777);
    mkdir(DIR_OWN, 0755);
    mkdir(DIR_LOCKED, 0755); /* stays root's */
    mkdir(VICTIM_DIR, 0755);
    close(open(VICTIM, O_CREAT | O_WRONLY, 0666));
    if (chown(DIR_OWN, TEST_UID, TEST_UID) != 0) {
        FAIL("setup", "chown errno %d", errno);
        return 0;
    }
    pid_t p = fork();
    if (p == 0) {
        if (setgroups(0, 0) != 0 || setgid(TEST_UID) != 0 || setuid(TEST_UID) != 0) {
            FAIL("setup", "setuid errno %d", errno);
            _exit(0);
        }
        as_user();
        _exit(0);
    }
    waitpid(p, 0, 0);
    return 0;
}
