/* SPDX-License-Identifier: GPL-2.0-only
 * tools/unterbau/t_dirtree.c -- what recursive removers (GNU rm, node's fs.rm, npm) need from directories.
 */
#define TNAME "dirtree"
#include "t.h"
#include "../dirremove/rmscan.h"
#include <fcntl.h>
#include <sys/stat.h>

#define DEPTH 8
#define ROOT "/tmp/dirtree"
#define MANY 600
#define MANY_SHM 40

static int open_dir(int at, const char *name)
{
    return openat(at, name, O_RDONLY | O_DIRECTORY);
}

static void rmdir_nonempty(void)
{
    mkdir(ROOT "/full", 0755);
    close(open(ROOT "/full/f", O_CREAT | O_WRONLY, 0644));
    int rc = rmdir(ROOT "/full");
    CHECK("rmdir_nonempty_enotempty", rc == -1 && errno == ENOTEMPTY, "rc=%d errno=%d", rc, errno);
    unlink(ROOT "/full/f");
    rmdir(ROOT "/full");
}

/* GNU rm climbs a deep tree with openat(fd, "..") and removes the child it came from. */
static void deep_climb(void)
{
    int fd = open_dir(AT_FDCWD, ROOT);
    int built = 0;
    for (int i = 0; i < DEPTH && fd >= 0; i++) {
        mkdirat(fd, "d", 0755);
        int child = open_dir(fd, "d");
        close(fd);
        fd = child;
        built += fd >= 0;
    }
    int removed = 0;
    while (removed < built) {
        int up = open_dir(fd, "..");
        close(fd);
        fd = up;
        if (fd < 0 || unlinkat(fd, "d", AT_REMOVEDIR) != 0)
            break;
        removed++;
    }
    CHECK("deep_climb_removes_all", built == DEPTH && removed == DEPTH, "built=%d removed=%d errno=%d", built, removed,
          errno);
    if (fd >= 0)
        close(fd);
}

/* ".." behind a symlink is the parent of the target, not of the link. */
static void dotdot_behind_symlink(void)
{
    struct stat want, got;
    mkdir(ROOT "/a", 0755);
    mkdir(ROOT "/a/b", 0755);
    mkdir(ROOT "/a/b/c", 0755);
    close(open(ROOT "/a/b/mark", O_CREAT | O_WRONLY, 0644));
    (void)!symlink("a/b/c", ROOT "/lnk");
    int fd = open_dir(AT_FDCWD, ROOT "/lnk/..");
    int ok = fd >= 0 && fstatat(fd, "mark", &got, 0) == 0 && stat(ROOT "/a/b/mark", &want) == 0;
    CHECK("dotdot_behind_symlink", ok && got.st_ino == want.st_ino, "fd=%d errno=%d", fd, errno);
    if (fd >= 0)
        close(fd);
    unlink(ROOT "/lnk");
    unlink(ROOT "/a/b/mark");
    rmdir(ROOT "/a/b/c");
    rmdir(ROOT "/a/b");
    rmdir(ROOT "/a");
}

/* rm -rf removes while it reads the directory: every entry that is left must still be delivered. */
static void remove_while_reading(const char *check, const char *dir, int count)
{
    int made = rmscan_fill(dir, count);
    int removed = rmscan_pass(dir);
    int left = rmscan_pass(dir);
    CHECK(check, made == count && removed >= count && left == 0, "made=%d removed=%d left=%d", made, removed, left);
}

int main(void)
{
    mkdir(ROOT, 0755);
    rmdir_nonempty();
    deep_climb();
    dotdot_behind_symlink();
    mkdir(ROOT "/many", 0755);
    remove_while_reading("remove_while_reading", ROOT "/many", MANY);
    rmdir(ROOT "/many");
    remove_while_reading("remove_while_reading_shm", "/dev/shm", MANY_SHM);
    rmdir(ROOT);
    return 0;
}
