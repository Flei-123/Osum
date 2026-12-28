/* SPDX-License-Identifier: GPL-2.0-only
 * A normal user may write through the descriptor that created a read-only file (git objects are made with 0444), and
 * may not add, remove or rename entries of a directory without write permission. */
#define TNAME "dirperm"
#include "t.h"
#include <fcntl.h>
#include <grp.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>

#define TEST_UID 1000
#define DIR_OWN "/tmp/dirperm"
#define DIR_LOCKED "/tmp/dirperm/locked"
#define VICTIM DIR_LOCKED "/victim"
#define VICTIM_DIR DIR_LOCKED "/vdir"
#define RO_FILE DIR_OWN "/object"
#define DIR_STICKY DIR_OWN "/sticky"
#define FOREIGN DIR_STICKY "/foreign"
#define MINE DIR_STICKY "/mine"

#define EXPECT(name, call, want) do { errno = 0; int r = (call); CHECK(name, r < 0 && errno == (want), "ret %d errno %d", r, errno); } while (0)
#define REFUSED(name, call) EXPECT(name, call, EACCES)
#define ALLOWED(name, call) do { errno = 0; int r = (call); CHECK(name, r >= 0, "errno %d", errno); } while (0)

static int bind_unix(const char *path)
{
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    strncpy(a.sun_path, path, sizeof a.sun_path - 1);
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    int r = bind(fd, (struct sockaddr *)&a, sizeof a);
    int saved = errno;
    close(fd);
    errno = saved;
    return r;
}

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
    REFUSED("rename_over_refused", rename(RO_FILE, VICTIM));
    REFUSED("bind_refused", bind_unix(DIR_LOCKED "/sock"));
    /* the same directory reached by another spelling must not slip past */
    REFUSED("dotdot_create_refused", open(DIR_OWN "/../dirperm/locked/dotdot", O_CREAT | O_WRONLY, 0644));
    REFUSED("slash_mkdir_refused", mkdir(DIR_LOCKED "//newdir2/", 0755));
    ALLOWED("link_to_locked", symlink(DIR_LOCKED, DIR_OWN "/door"));
    REFUSED("via_link_create_refused", open(DIR_OWN "/door/new", O_CREAT | O_WRONLY, 0644));
    REFUSED("via_link_unlink_refused", unlink(DIR_OWN "/door/victim"));
}

/* What the person sees first (EEXIST, ENOENT) does not depend on the rights of the directory. */
static void answers_before_rights(void)
{
    EXPECT("mkdir_existing_eexist", mkdir(VICTIM_DIR, 0755), EEXIST);
    EXPECT("unlink_missing_enoent", unlink(DIR_LOCKED "/none"), ENOENT);
    EXPECT("create_no_parent_enoent", open(DIR_OWN "/none/x", O_CREAT | O_WRONLY, 0644), ENOENT);
}

static void own_dir_works(void)
{
    ALLOWED("own_create", open(DIR_OWN "/a", O_CREAT | O_WRONLY, 0644));
    ALLOWED("own_rename", rename(DIR_OWN "/a", DIR_OWN "/b"));
    ALLOWED("own_unlink", unlink(DIR_OWN "/b"));
    ALLOWED("own_mkdir", mkdir(DIR_OWN "/d", 0755));
    ALLOWED("own_rmdir", rmdir(DIR_OWN "/d"));
    ALLOWED("own_bind", bind_unix(DIR_OWN "/sock"));
    unlink(DIR_OWN "/sock");
    unlink(DIR_OWN "/door");
}

static void sticky_keeps_foreign_entries(void)
{
    EXPECT("sticky_unlink_refused", unlink(FOREIGN), EPERM);
    EXPECT("sticky_rename_refused", rename(FOREIGN, DIR_OWN "/taken"), EPERM);
    ALLOWED("sticky_create", open(MINE, O_CREAT | O_WRONLY, 0644));
    EXPECT("sticky_replace_refused", rename(MINE, FOREIGN), EPERM);
    ALLOWED("sticky_own_rename", rename(MINE, DIR_STICKY "/mine2"));
    ALLOWED("sticky_own_unlink", unlink(DIR_STICKY "/mine2"));
}

/* The boot opens /tmp to everyone with the sticky bit, whatever mode the image gave it. */
static void scratch_is_shared(void)
{
    struct stat st = { 0 };
    int r = stat("/tmp", &st);
    CHECK("tmp_is_sticky_1777", r == 0 && (st.st_mode & 07777) == 01777, "ret %d mode %o", r, st.st_mode & 07777);
}

static void as_user(void)
{
    ALLOWED("tmp_create", open("/tmp/dirperm_user", O_CREAT | O_WRONLY, 0644));
    ALLOWED("tmp_unlink", unlink("/tmp/dirperm_user"));
    int fd = open(RO_FILE, O_CREAT | O_EXCL | O_RDWR, 0444);
    CHECK("create_readonly_rdwr", fd >= 0, "errno %d", errno);
    CHECK("write_through_creator_fd", fd >= 0 && write(fd, "data", 4) == 4, "errno %d", errno);
    if (fd >= 0)
        close(fd);
    errno = 0;
    fd = open(RO_FILE, O_RDWR);
    CHECK("reopen_readonly_refused", fd < 0 && errno == EACCES, "fd %d errno %d", fd, errno);
    locked_dir_stays_unchanged();
    answers_before_rights();
    own_dir_works();
    sticky_keeps_foreign_entries();
}

int main(void)
{
    scratch_is_shared();
    unlink(RO_FILE);
    mkdir("/tmp", 0777);
    mkdir(DIR_OWN, 0755);
    mkdir(DIR_LOCKED, 0755); /* stays root's */
    mkdir(VICTIM_DIR, 0755);
    close(open(VICTIM, O_CREAT | O_WRONLY, 0666));
    mkdir(DIR_STICKY, 0755); /* root's, open to all, as /tmp */
    chmod(DIR_STICKY, 01777);
    close(open(FOREIGN, O_CREAT | O_WRONLY, 0666));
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
