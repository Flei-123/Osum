/* iovsock: sendmsg/recvmsg with several buffers on internet sockets. musl's DNS resolver sends the length and the
 * query of its TCP fallback as two buffers; while the kernel refused that, long answers never resolved. */
#define TNAME "iovsock"
#include "t.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/uio.h>

static long transfer(int from, int to, struct sockaddr_in *dst, char *head, char *body)
{
    struct iovec out[2] = { { "ab", 2 }, { "cdef", 4 } };
    struct msghdr mh = { 0 };
    mh.msg_iov = out;
    mh.msg_iovlen = 2;
    if (dst) {
        mh.msg_name = dst;
        mh.msg_namelen = sizeof *dst;
    }
    if (sendmsg(from, &mh, 0) != 6)
        return -1;
    struct iovec in[2] = { { head, 2 }, { body, 4 } };
    struct msghdr got = { 0 };
    got.msg_iov = in;
    got.msg_iovlen = 2;
    return recvmsg(to, &got, 0);
}

static void check(const char *name, int from, int to, struct sockaddr_in *dst)
{
    char head[2] = { 0 }, body[4] = { 0 };
    errno = 0;
    long n = transfer(from, to, dst, head, body);
    CHECK(name, n == 6 && !memcmp(head, "ab", 2) && !memcmp(body, "cdef", 4), "ret %ld errno %d", n, errno);
}

int main(void)
{
    struct sockaddr_in lo = { 0 };
    lo.sin_family = AF_INET;
    lo.sin_port = htons(40054);
    lo.sin_addr.s_addr = inet_addr("127.0.0.1");

    int srv = socket(AF_INET, SOCK_DGRAM, 0), cli = socket(AF_INET, SOCK_DGRAM, 0);
    bind(srv, (struct sockaddr *)&lo, sizeof lo);
    check("udp_two_buffers", cli, srv, &lo);

    int lst = socket(AF_INET, SOCK_STREAM, 0), con = socket(AF_INET, SOCK_STREAM, 0);
    bind(lst, (struct sockaddr *)&lo, sizeof lo);
    listen(lst, 1);
    connect(con, (struct sockaddr *)&lo, sizeof lo);
    int acc = accept(lst, 0, 0);
    check("tcp_two_buffers", con, acc, 0);
    return 0;
}
