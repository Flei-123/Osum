#define TNAME "scmfds"
#include "t.h"
#include <fcntl.h>
#include <stdint.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>

/* SCM_RIGHTS queue: many descriptors per message, several messages queued, all-or-nothing push,
 * MSG_CTRUNC, MSG_CMSG_CLOEXEC. Each passed descriptor is the read end of a pipe holding one id byte. */

#define MAXF 256
#define SCM_MAX_FD 253 /* Linux limit per message; one more must give EINVAL */

static int send_fds(int sk, const int *fds, int n, int flags)
{
    char data = 'x';
    struct iovec iov = { &data, 1 };
    union { struct cmsghdr h; char b[CMSG_SPACE(sizeof(int) * MAXF)]; } u;
    memset(&u, 0, sizeof u);
    struct msghdr m;
    memset(&m, 0, sizeof m);
    m.msg_iov = &iov;
    m.msg_iovlen = 1;
    m.msg_control = u.b;
    m.msg_controllen = CMSG_SPACE(sizeof(int) * n);
    struct cmsghdr *c = CMSG_FIRSTHDR(&m);
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(sizeof(int) * n);
    memcpy(CMSG_DATA(c), fds, sizeof(int) * n);
    /* raw syscall: musl's sendmsg() itself refuses control data above 1024 bytes (ENOMEM), i.e. above 252 descriptors */
    return (int)syscall(SYS_sendmsg, sk, &m, flags);
}

/* returns number of descriptors received (or -1); *mflags gets msg_flags */
static int recv_fds(int sk, int *out, int room, int flags, int *mflags)
{
    char data[64];
    struct iovec iov = { data, sizeof data };
    union { struct cmsghdr h; char b[CMSG_SPACE(sizeof(int) * MAXF)]; } u;
    memset(&u, 0, sizeof u);
    struct msghdr m;
    memset(&m, 0, sizeof m);
    m.msg_iov = &iov;
    m.msg_iovlen = 1;
    m.msg_control = u.b;
    m.msg_controllen = CMSG_SPACE(sizeof(int) * room);
    if (recvmsg(sk, &m, flags) < 0) return -1;
    if (mflags) *mflags = m.msg_flags;
    int n = 0;
    for (struct cmsghdr *c = CMSG_FIRSTHDR(&m); c; c = CMSG_NXTHDR(&m, c)) {
        if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS) {
            int k = (int)((c->cmsg_len - CMSG_LEN(0)) / sizeof(int));
            memcpy(out + n, CMSG_DATA(c), sizeof(int) * k);
            n += k;
        }
    }
    return n;
}

/* A recvmsg returns the descriptors of one sent message at most (like Linux), so collect until `want` arrived. */
static int recv_all(int sk, int *out, int want)
{
    int total = 0, mf;
    for (int guard = 0; guard < 8 && total < want; guard++) {
        int n = recv_fds(sk, out + total, want - total, total ? MSG_DONTWAIT : 0, &mf);
        if (n <= 0) break;
        total += n;
    }
    return total;
}

/* make k pipes; ids base..base+k-1; fills rd[] (read ends), closes write ends */
static int mkpipes(int *rd, int k, int base)
{
    for (int i = 0; i < k; i++) {
        int p[2];
        if (pipe(p) != 0) return -1;
        unsigned char id = (unsigned char)(base + i);
        if (write(p[1], &id, 1) != 1) return -1;
        close(p[1]);
        rd[i] = p[0];
    }
    return 0;
}

static int ids_ok(const int *fds, int k, int base)
{
    for (int i = 0; i < k; i++) {
        unsigned char id = 0;
        if (read(fds[i], &id, 1) != 1 || id != (unsigned char)(base + i)) return 0;
    }
    return 1;
}

/* k descriptors of ONE pipe (dup): the guest has far fewer pipes than the 253 descriptors a message may carry */
static int mkdups(int *rd, int k, int id)
{
    int p[2];
    if (pipe(p) != 0) return -1;
    unsigned char b = (unsigned char)id;
    if (write(p[1], &b, 1) != 1) return -1;
    close(p[1]);
    for (int i = 0; i < k; i++) {
        rd[i] = i == 0 ? p[0] : dup(p[0]);
        if (rd[i] < 0) return -1;
    }
    return 0;
}

/* every descriptor is open and the first one reads the id byte of mkdups() */
static int dups_ok(const int *fds, int k, int id)
{
    for (int i = 0; i < k; i++)
        if (fcntl(fds[i], F_GETFD) < 0) return 0;
    return ids_ok(fds, 1, id);
}

static void closeall(const int *fds, int k)
{
    for (int i = 0; i < k; i++) close(fds[i]);
}

int main(void)
{
    int sv[2], src[MAXF], got[MAXF], mf = 0;
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) != 0) {
        GAP("socketpair", "errno=%d", errno);
        return 0;
    }

    /* 1. seven descriptors in one message (Firefox IPC sends up to 7+) */
    mkpipes(src, 7, 10);
    int r = send_fds(sv[0], src, 7, 0);
    CHECKC("send_7", r == 1, "r=%d", r);
    closeall(src, 7);
    int n = recv_fds(sv[1], got, 7, 0, &mf);
    CHECK("recv_7", n == 7 && ids_ok(got, 7, 10), "n=%d", n);
    closeall(got, n > 0 ? n : 0);

    /* 2. sixteen in one message */
    mkpipes(src, 16, 40);
    r = send_fds(sv[0], src, 16, 0);
    CHECKC("send_16", r == 1, "r=%d", r);
    closeall(src, 16);
    n = recv_fds(sv[1], got, 16, 0, &mf);
    CHECK("recv_16", n == 16 && ids_ok(got, 16, 40), "n=%d", n);
    closeall(got, n > 0 ? n : 0);

    /* 3. two messages with four descriptors each queued before the first recv */
    int a[4], b[4];
    mkpipes(a, 4, 70);
    mkpipes(b, 4, 80);
    int r1 = send_fds(sv[0], a, 4, MSG_DONTWAIT);
    int r2 = send_fds(sv[0], b, 4, MSG_DONTWAIT);
    CHECKC("queue_two_msgs", r1 == 1 && r2 == 1, "r1=%d r2=%d errno=%d", r1, r2, errno);
    closeall(a, 4);
    closeall(b, 4);
    n = recv_all(sv[1], got, 8);
    int okq = n == 8 && ids_ok(got, 4, 70) && ids_ok(got + 4, 4, 80);
    CHECK("queue_two_msgs_order", okq, "n=%d", n);
    closeall(got, n > 0 ? n : 0);

    /* 2b. Firefox IPC batches many descriptors (shmem, files, ports) into one message: Linux allows 253 */
    mkpipes(src, 64, 20);
    r = send_fds(sv[0], src, 64, 0);
    CHECKC("send_64", r == 1, "r=%d errno=%d", r, errno);
    closeall(src, 64);
    n = recv_fds(sv[1], got, 64, 0, &mf);
    CHECK("recv_64", n == 64 && ids_ok(got, 64, 20), "n=%d", n);
    closeall(got, n > 0 ? n : 0);
    int mk = mkdups(src, SCM_MAX_FD, 30);
    r = send_fds(sv[0], src, SCM_MAX_FD, 0);
    CHECKC("send_253", r == 1 && mk == 0, "r=%d errno=%d mk=%d", r, errno, mk);
    closeall(src, SCM_MAX_FD);
    n = recv_fds(sv[1], got, SCM_MAX_FD, 0, &mf);
    CHECK("recv_253", n == SCM_MAX_FD && dups_ok(got, SCM_MAX_FD, 30), "n=%d", n);
    closeall(got, n > 0 ? n : 0);
    mkdups(src, SCM_MAX_FD + 1, 40);
    errno = 0;
    r = send_fds(sv[0], src, SCM_MAX_FD + 1, MSG_DONTWAIT);
    CHECK("send_254_einval", r < 0 && errno == EINVAL, "r=%d errno=%d", r, errno);
    closeall(src, SCM_MAX_FD + 1);

    /* 4. all-or-nothing: 255 queued (253 + 2), a 2-descriptor message must fail whole (EAGAIN), queue stays at 255 */
    int big[255], two[2], total = 0;
    mkdups(big, 255, 100);
    r = send_fds(sv[0], big, SCM_MAX_FD, MSG_DONTWAIT);
    int r2b = send_fds(sv[0], big + SCM_MAX_FD, 2, MSG_DONTWAIT);
    CHECKC("fill_255", r == 1 && r2b == 1, "r=%d r2=%d errno=%d", r, r2b, errno);
    closeall(big, 255);
    mkpipes(two, 2, 120);
    errno = 0;
    r = send_fds(sv[0], two, 2, MSG_DONTWAIT);
    CHECK("full_is_eagain", r < 0 && errno == EAGAIN, "r=%d errno=%d", r, errno);
    closeall(two, 2);
    total = recv_all(sv[1], got, 256);
    CHECK("atomic_no_partial", total == 255 && dups_ok(got, 255, 100), "total=%d (a partial push leaves extra descriptors)", total);
    closeall(got, total);

    /* 5. control buffer too small: MSG_CTRUNC, the descriptors that do not fit are closed (Linux scm_detach_fds) */
    mkpipes(src, 4, 130);
    r = send_fds(sv[0], src, 4, 0);
    closeall(src, 4);
    char one = 'y';
    (void)!write(sv[0], &one, 1); /* more data so the second recv has something to read */
    n = recv_fds(sv[1], got, 2, 0, &mf);
    CHECK("small_ctl_ctrunc", n == 2 && (mf & MSG_CTRUNC) != 0, "n=%d flags=%d", n, mf);
    int ok1 = n == 2 && ids_ok(got, 2, 130);
    closeall(got, n > 0 ? n : 0);
    (void)!write(sv[0], &one, 1);
    n = recv_fds(sv[1], got, 2, MSG_DONTWAIT, &mf);
    CHECK("small_ctl_rest_dropped", ok1 && n == 0, "n=%d", n);
    closeall(got, n > 0 ? n : 0);
    char drain[64];
    while (recv(sv[1], drain, sizeof drain, MSG_DONTWAIT) > 0) {}

    /* 6. MSG_CMSG_CLOEXEC */
    mkpipes(src, 1, 150);
    r = send_fds(sv[0], src, 1, 0);
    close(src[0]);
    n = recv_fds(sv[1], got, 1, MSG_CMSG_CLOEXEC, &mf);
    int fl = n == 1 ? fcntl(got[0], F_GETFD) : -1;
    CHECK("cmsg_cloexec", n == 1 && fl >= 0 && (fl & FD_CLOEXEC), "n=%d fl=%d", n, fl);
    closeall(got, n > 0 ? n : 0);

    /* 7. a received descriptor lands in a freed stdio slot (Firefox content has stderr closed) */
    int sq[2];
    socketpair(AF_UNIX, SOCK_SEQPACKET, 0, sq);
    mkpipes(src, 1, 160);
    int hi = dup(sv[1]);
    close(2);
    r = send_fds(sv[0], src, 1, 0);
    close(src[0]);
    n = recv_fds(hi, got, 1, MSG_CMSG_CLOEXEC, &mf);
    int slot = n == 1 ? got[0] : -1;
    int gfd = slot >= 0 ? fcntl(slot, F_GETFD) : -1;
    struct stat st;
    int fst = slot >= 0 ? fstat(slot, &st) : -1;
    CHECK("stdio_slot_reused", slot == 2, "slot=%d", slot);
    CHECK("stdio_slot_getfd", gfd >= 0 && (gfd & FD_CLOEXEC), "gfd=%d errno=%d", gfd, errno);
    CHECK("stdio_slot_fstat", fst == 0, "fstat=%d errno=%d", fst, errno);
    CHECK("stdio_slot_read", slot >= 0 && ids_ok(got, 1, 160), "slot=%d", slot);
    closeall(got, n > 0 ? n : 0);
    close(hi);
    /* 8. the same over SOCK_SEQPACKET (SandboxBroker) */
    int hold = dup(sv[1]);
    mkpipes(src, 1, 170);
    hi = dup(sq[1]);
    close(hold);
    r = send_fds(sq[0], src, 1, 0);
    int send_errno = errno;
    close(src[0]);
    n = recv_fds(hi, got, 1, MSG_CMSG_CLOEXEC, &mf);
    slot = n == 1 ? got[0] : -1;
    gfd = slot >= 0 ? fcntl(slot, F_GETFD) : -1;
    fst = slot >= 0 ? fstat(slot, &st) : -1;
    CHECK("seq_slot_reused", slot == 2, "slot=%d send=%d send_errno=%d recv=%d sq=%d,%d hi=%d", slot, r, send_errno, n, sq[0], sq[1], hi);
    CHECK("seq_slot_getfd", gfd >= 0 && (gfd & FD_CLOEXEC), "gfd=%d errno=%d", gfd, errno);
    CHECK("seq_slot_fstat", fst == 0, "fstat=%d errno=%d", fst, errno);
    CHECK("seq_slot_read", slot >= 0 && ids_ok(got, 1, 170), "slot=%d", slot);
    closeall(got, n > 0 ? n : 0);
    close(hi);
    return 0;
}
