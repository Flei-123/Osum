// A writer sends and closes at once while another thread is inside read():
// the reader must get every byte before it sees the end of the stream.
#define TNAME "eofrace"
#include "t.h"
#include <fcntl.h>
#include <pthread.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/un.h>

#define ROUNDS 3000
#define MESSAGE "payload"
#define MESSAGE_LEN 7
#define SOCK_PATH "/tmp/eofrace.sock"

enum reader_call { CALL_READ, CALL_RECV, CALL_RECVMSG };

static pthread_barrier_t start_line;
static int write_end;

static void *send_and_close(void *unused)
{
    (void)unused;
    for (int i = 0; i < ROUNDS; i++) {
        pthread_barrier_wait(&start_line);
        (void)!write(write_end, MESSAGE, MESSAGE_LEN);
        close(write_end);
        pthread_barrier_wait(&start_line);
    }
    return NULL;
}

static ssize_t take(int fd, char *buf, size_t len, enum reader_call call)
{
    struct iovec iov = { buf, len };
    struct msghdr msg = { .msg_iov = &iov, .msg_iovlen = 1 };
    if (call == CALL_RECV)
        return recv(fd, buf, len, 0);
    if (call == CALL_RECVMSG)
        return recvmsg(fd, &msg, 0);
    return read(fd, buf, len);
}

// Spins on a non-blocking end so that many looks fall into the writer's window.
static int bytes_until_eof(int fd, enum reader_call call)
{
    char buf[64];
    int total = 0;
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    for (;;) {
        ssize_t n = take(fd, buf, sizeof buf, call);
        if (n > 0)
            total += n;
        else if (n == 0)
            return total;
        else if (errno != EAGAIN)
            return -errno;
    }
}

static int open_pipe(int *rd, int *wr)
{
    int fds[2];
    if (pipe(fds) != 0)
        return -1;
    *rd = fds[0];
    *wr = fds[1];
    return 0;
}

static int open_pair(int *rd, int *wr)
{
    int fds[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) != 0)
        return -1;
    *rd = fds[0];
    *wr = fds[1];
    return 0;
}

static void run_case(const char *name, int (*open_ends)(int *, int *), enum reader_call call)
{
    pthread_t writer;
    int lost = 0, first_bad = 0;
    pthread_create(&writer, NULL, send_and_close, NULL);
    for (int i = 0; i < ROUNDS; i++) {
        int rd = -1, wr = -1;
        if (open_ends(&rd, &wr) != 0) {
            FAIL(name, "setup round=%d errno=%d", i, errno);
            exit(1);
        }
        write_end = wr;
        pthread_barrier_wait(&start_line);
        int got = bytes_until_eof(rd, call);
        if (got != MESSAGE_LEN && lost++ == 0)
            first_bad = got;
        pthread_barrier_wait(&start_line);
        close(rd);
    }
    pthread_join(writer, NULL);
    CHECK(name, lost == 0, "lost=%d of %d first_got=%d", lost, ROUNDS, first_bad);
}

int main(void)
{
    pthread_barrier_init(&start_line, NULL, 2);
    run_case("pipe_read", open_pipe, CALL_READ);
    run_case("unix_read", open_pair, CALL_READ);
    run_case("unix_recv", open_pair, CALL_RECV);
    run_case("unix_recvmsg", open_pair, CALL_RECVMSG);
    return 0;
}
