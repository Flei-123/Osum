/* SPDX-License-Identifier: GPL-2.0-only
 * tools/wayland/asuid.c -- start a program under another user id (the way xfxd starts wayd and Firefox for the session user).
 *
 *   asuid <uid> <program> [args...]
 *
 * The gates run wayd as root by default, which hides every permission problem a session user hits (bus segment reads, files in
 * /tmp). input.sh WAYD_UID=<uid> starts wayd through this launcher instead.
 */
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: asuid <uid> <program> [args...]\n");
        return 2;
    }
    uid_t uid = (uid_t)atol(argv[1]);
    if (setgid((gid_t)uid) != 0 || setuid(uid) != 0) {
        fprintf(stderr, "asuid: cannot become uid %u\n", (unsigned)uid);
        return 3;
    }
    execv(argv[2], argv + 2);
    fprintf(stderr, "asuid: cannot start %s\n", argv[2]);
    return 127;
}
