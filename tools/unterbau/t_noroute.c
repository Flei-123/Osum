/* noroute: without an address or route the kernel answers ENETUNREACH at once, and the own host name resolves
 * locally (Firefox looks it up for its profile lock and stalled 10 s on every start). */
#define TNAME "noroute"
#include "t.h"
#include <arpa/inet.h>
#include <netdb.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <time.h>

#define OFF_LINK "1.1.1.1"
/* musl waits 5 s for a server that never answers; anything near that means the name was asked over DNS */
#define LOOKUP_LIMIT_MS 1000

static struct sockaddr_in at(const char *ip, int port)
{
    struct sockaddr_in a;
    memset(&a, 0, sizeof a);
    a.sin_family = AF_INET;
    a.sin_port = htons(port);
    a.sin_addr.s_addr = inet_addr(ip);
    return a;
}

static long now_ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

static void unreachable(const char *name, int type, int use_sendto)
{
    struct sockaddr_in a = at(OFF_LINK, 53);
    int s = socket(AF_INET, type, 0);
    errno = 0;
    long r = use_sendto ? (long)sendto(s, "x", 1, 0, (struct sockaddr *)&a, sizeof a)
                        : (long)connect(s, (struct sockaddr *)&a, sizeof a);
    CHECK(name, r == -1 && errno == ENETUNREACH, "ret %ld errno %d", r, errno);
    close(s);
}

int main(void)
{
    unreachable("udp_connect", SOCK_DGRAM, 0);
    unreachable("udp_sendto", SOCK_DGRAM, 1);
    unreachable("tcp_connect", SOCK_STREAM, 0);

    struct sockaddr_in lo = at("127.0.0.1", 40053);
    int srv = socket(AF_INET, SOCK_DGRAM, 0), cli = socket(AF_INET, SOCK_DGRAM, 0);
    char b[4];
    int ok = bind(srv, (struct sockaddr *)&lo, sizeof lo) == 0
          && sendto(cli, "hi", 2, 0, (struct sockaddr *)&lo, sizeof lo) == 2 && recv(srv, b, sizeof b, 0) == 2;
    CHECK("loopback_udp", ok, "errno %d", errno);

    /* The own host name must come from /etc/hosts: a DNS query for it blocks every program that looks it up. */
    char host[64] = "";
    struct addrinfo *res = 0;
    gethostname(host, sizeof host - 1);
    long t0 = now_ms();
    int rc = getaddrinfo(host, 0, 0, &res);
    long spent = now_ms() - t0;
    CHECK("own_name_resolves_fast", rc == 0 && spent < LOOKUP_LIMIT_MS, "'%s' rc %d after %ld ms", host, rc, spent);
    return 0;
}
