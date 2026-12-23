/* getsockopt(SOL_SOCKET) tells what a descriptor was made with: python's socket(fileno=fd) and with it the
 * multiprocessing forkserver depend on it. Runs unchanged on a Linux host. */
#define TNAME "sockorigin"
#include "t.h"
#include <netinet/in.h>
#include <sys/socket.h>

static int option(int fd, int name)
{
    int value = -1;
    socklen_t len = sizeof value;
    return getsockopt(fd, SOL_SOCKET, name, &value, &len) == 0 && len == sizeof value ? value : -errno;
}

static void check(const char *name, int fd, int domain, int type, int protocol)
{
    int d = option(fd, SO_DOMAIN), t = option(fd, SO_TYPE), p = option(fd, SO_PROTOCOL);
    CHECK(name, fd >= 0 && d == domain && t == type && p == protocol, "fd=%d domain=%d type=%d protocol=%d", fd, d, t,
          p);
}

int main(void)
{
    int pair[2] = { -1, -1 };
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, pair) != 0)
        FAIL("pair", "errno=%d", errno);
    check("pair", pair[0], AF_UNIX, SOCK_STREAM, 0);
    check("unix_stream", socket(AF_UNIX, SOCK_STREAM, 0), AF_UNIX, SOCK_STREAM, 0);
    check("unix_dgram", socket(AF_UNIX, SOCK_DGRAM, 0), AF_UNIX, SOCK_DGRAM, 0);
    check("tcp", socket(AF_INET, SOCK_STREAM, 0), AF_INET, SOCK_STREAM, IPPROTO_TCP);
    check("udp", socket(AF_INET, SOCK_DGRAM, 0), AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    return 0;
}
