#define TNAME "procself"
#include "t.h"
#include <fcntl.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <elf.h>
#include <sys/stat.h>
#include <sys/wait.h>

extern char **environ;

static int slurp(const char *path, char *out, size_t cap)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0)
        return -1;
    ssize_t n = read(fd, out, cap - 1);
    close(fd);
    if (n < 0)
        return -1;
    out[n] = 0;
    return (int)n;
}

static void test_environ(void)
{
    char buf[4096];
    int n = slurp("/proc/self/environ", buf, sizeof buf);
    int entries = 0, expected = 0, match = 1;
    for (int i = 0; i < n; i += strlen(buf + i) + 1) {
        if (!environ[entries] || strcmp(buf + i, environ[entries]))
            match = 0;
        entries++;
    }
    while (environ[expected])
        expected++;
    CHECK("environ_matches", n >= 0 && match && entries == expected, "n=%d entries=%d expected=%d", n, entries, expected);
}

static void test_comm_statm(void)
{
    char buf[256];
    CHECK("comm_newline", slurp("/proc/self/comm", buf, sizeof buf) > 1 && buf[strlen(buf) - 1] == '\n', "comm=%s", buf);
    long size = 0, res = 0;
    CHECK("statm_fields", slurp("/proc/self/statm", buf, sizeof buf) > 0 && sscanf(buf, "%ld %ld", &size, &res) == 2 && size > 0 && res > 0, "buf=%s", buf);
    CHECK("oom_score_adj_zero", slurp("/proc/self/oom_score_adj", buf, sizeof buf) > 0 && atoi(buf) == 0, "buf=%s", buf);
    CHECK("oom_score_num", slurp("/proc/self/oom_score", buf, sizeof buf) > 0 && atoi(buf) >= 0, "buf=%s", buf);
    CHECK("personality_zero", slurp("/proc/self/personality", buf, sizeof buf) == 9 && !strcmp(buf, "00000000\n"), "buf=%s", buf);
}

static void test_auxv(void)
{
    Elf64_auxv_t av[64];
    int fd = open("/proc/self/auxv", O_RDONLY);
    ssize_t n = fd < 0 ? -1 : read(fd, av, sizeof av);
    if (fd >= 0)
        close(fd);
    int pagesz = 0, last_null = 0;
    for (ssize_t i = 0; i * (ssize_t)sizeof av[0] < n; i++) {
        if (av[i].a_type == AT_PAGESZ && av[i].a_un.a_val == 4096)
            pagesz = 1;
        last_null = av[i].a_type == AT_NULL;
    }
    CHECK("auxv_pagesz_null", n > 0 && pagesz && last_null, "n=%zd", n);
}

static void test_io_mounts_rollup(void)
{
    char buf[4096];
    CHECK("io_fields", slurp("/proc/self/io", buf, sizeof buf) > 0 && strstr(buf, "rchar:") && strstr(buf, "write_bytes:"), "buf=%s", buf);
    CHECK("mounts_root", slurp("/proc/self/mounts", buf, sizeof buf) > 0 && strstr(buf, " / "), "buf=%s", buf);
    CHECK("rollup_rss", slurp("/proc/self/smaps_rollup", buf, sizeof buf) > 0 && strstr(buf, "[rollup]") && strstr(buf, "Rss:"), "buf=%s", buf);
}

/* /proc/self/exe and /proc/self/cwd: calls that follow links reach the target (Chromium
 * re-executes itself this way), readlink and lstat still see the link. */
#define REEXEC_ARG "--reexec"
#define REEXEC_STATUS 42
#define SELFEXE_ARG "--selfexe"

static void test_self_links(void)
{
    char path[512] = { 0 }, magic[4] = { 0 };
    struct stat st, lst;
    ssize_t n = readlink("/proc/self/exe", path, sizeof path - 1);
    CHECK("exe_readlink", n > 0 && path[0] == '/', "n=%zd errno=%d", n, errno);
    CHECK("exe_lstat_is_link", lstat("/proc/self/exe", &lst) == 0 && S_ISLNK(lst.st_mode), "mode=%o", lst.st_mode);
    CHECK("exe_stat_follows", stat("/proc/self/exe", &st) == 0 && S_ISREG(st.st_mode), "mode=%o errno=%d", st.st_mode, errno);
    CHECK("exe_access_follows", access("/proc/self/exe", X_OK) == 0, "errno=%d", errno);
    int fd = open("/proc/self/exe", O_RDONLY);
    CHECK("exe_open_follows", fd >= 0 && read(fd, magic, 4) == 4 && !memcmp(magic, ELFMAG, 4), "fd=%d errno=%d", fd, errno);
    if (fd >= 0)
        close(fd);
    CHECK("cwd_stat_follows", stat("/proc/self/cwd", &st) == 0 && S_ISDIR(st.st_mode), "mode=%o errno=%d", st.st_mode, errno);

    int status = 0;
    pid_t child = fork();
    if (child == 0) {
        char *args[] = { path, REEXEC_ARG, 0 };
        execv("/proc/self/exe", args);
        _exit(errno);
    }
    waitpid(child, &status, 0);
    CHECK("exe_reexec", WIFEXITED(status) && WEXITSTATUS(status) == REEXEC_STATUS, "status=0x%x", status);
}

/* A program started through a symlink chain must report its real file (musl derives $ORIGIN
 * from it: java via /usr/bin/java), and getcwd must report the real directory. */
static int report_selfexe(const char *expected)
{
    char path[512] = { 0 };
    ssize_t n = readlink("/proc/self/exe", path, sizeof path - 1);
    return n > 0 && !strcmp(path, expected) ? REEXEC_STATUS : 1;
}

static void test_symlink_paths(void)
{
    char self[512] = { 0 }, cwd[512] = { 0 };
    int status = 0;
    ssize_t n = readlink("/proc/self/exe", self, sizeof self - 1);
    unlink("/tmp/ps.link1");
    unlink("/tmp/ps.link2");
    unlink("/tmp/ps.dirlink");
    rmdir("/tmp/ps.dir");
    int made = n > 0 && !symlink(self, "/tmp/ps.link1") && !symlink("ps.link1", "/tmp/ps.link2")
        && !mkdir("/tmp/ps.dir", 0755) && !symlink("ps.dir", "/tmp/ps.dirlink");
    CHECK("symlinks_made", made, "errno=%d", errno);

    pid_t child = fork();
    if (child == 0) {
        execl("/tmp/ps.link2", "ps.link2", SELFEXE_ARG, self, (char *)0);
        _exit(errno);
    }
    waitpid(child, &status, 0);
    CHECK("exe_via_symlink_is_real", WIFEXITED(status) && WEXITSTATUS(status) == REEXEC_STATUS, "status=0x%x", status);

    CHECK("cwd_via_symlink_is_real", !chdir("/tmp/ps.dirlink") && getcwd(cwd, sizeof cwd) && !strcmp(cwd, "/tmp/ps.dir"), "cwd=%s errno=%d", cwd, errno);
    CHECK("cwd_back", !chdir("/"), "errno=%d", errno);
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], REEXEC_ARG))
        return REEXEC_STATUS;
    if (argc > 2 && !strcmp(argv[1], SELFEXE_ARG))
        return report_selfexe(argv[2]);
    alarm(60);
    test_environ();
    test_comm_statm();
    test_auxv();
    test_io_mounts_rollup();
    test_self_links();
    test_symlink_paths();
    return 0;
}
