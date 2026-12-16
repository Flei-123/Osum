#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/syscall.h>

#define SYS_OSUM_LOCK 1870
#define SESSION_SET_OWNER 7

static int set_owner(long uid)
{
    long r = syscall(SYS_OSUM_LOCK, SESSION_SET_OWNER, uid, 0);
    printf("sessctl: owner=%ld rc=%ld\n", uid, r);
    return r == 0 ? 0 : 1;
}

static int run_as(long uid, char **argv)
{
    if (setgid(uid) != 0 || setuid(uid) != 0) {
        printf("sessctl: setuid %ld failed\n", uid);
        return 1;
    }
    printf("sessctl: running as uid=%d euid=%d\n", (int)getuid(), (int)geteuid());
    fflush(stdout);
    execv(argv[0], argv);
    printf("sessctl: exec failed\n");
    return 1;
}

int main(int argc, char **argv)
{
    if (argc >= 3 && strcmp(argv[1], "owner") == 0) {
        return set_owner(atol(argv[2]));
    }
    if (argc >= 4 && strcmp(argv[1], "run") == 0) {
        return run_as(atol(argv[2]), argv + 3);
    }
    printf("usage: sessctl owner <uid> | sessctl run <uid> <path> [args]\n");
    return 2;
}
