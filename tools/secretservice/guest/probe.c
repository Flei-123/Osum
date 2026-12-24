// SPDX-License-Identifier: GPL-2.0-only
// An ordinary static Linux program that behaves like a hostile app: it talks to vaultd over the raw kernel bus, starts
// native tools and tries to take over other processes. Built with plain musl-gcc, so the kernel loads it like any
// foreign binary.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ptrace.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <unistd.h>

#define SYS_BUS 1960
#define SYS_ORIGIN 1990
#define BUS_REGISTER 1
#define BUS_FIND 2
#define BUS_SEND 3
#define BUS_RECEIVE 4
#define FRAME_BYTES 64
#define FRAME_HEAD 8
#define FRAME_PAYLOAD 56
#define FRAME_MAGIC 0xA7
#define KIND_REQUEST 1
#define KIND_REPLY 2
#define FLAG_FIRST 1
#define FLAG_LAST 2
#define ORIGIN_GET 0
#define ORIGIN_SET 1
#define WAIT_ROUNDS 80
#define WAIT_MS 100

static long bus(long op, const void *a, long b, long c, long d)
{
    return syscall(SYS_BUS, op, a, b, c, d);
}

static int print_origin(void)
{
    char label[32] = {0};
    syscall(SYS_ORIGIN, ORIGIN_GET, 0L, label);
    printf("PROBE origin=[%s] uid=%d\n", label, getuid());
    return 0;
}

static int send_request(long service, const char *text)
{
    size_t length = strlen(text), offset = 0;
    int first = 1;
    while (first || offset < length) {
        unsigned char frame[FRAME_BYTES] = {FRAME_MAGIC, KIND_REQUEST};
        size_t part = length - offset > FRAME_PAYLOAD ? FRAME_PAYLOAD : length - offset;
        uint32_t id = 77;
        frame[2] = (first ? FLAG_FIRST : 0) | (offset + part >= length ? FLAG_LAST : 0);
        frame[3] = part;
        memcpy(frame + 4, &id, sizeof id);
        memcpy(frame + FRAME_HEAD, text + offset, part);
        if (bus(BUS_SEND, (void *)service, (long)frame, FRAME_BYTES, 0) < 0)
            return -1;
        offset += part;
        first = 0;
    }
    return 0;
}

// `request` uses ';' for the newlines of the vaultd wire format.
static int ask_vault(char *request)
{
    char name[32];
    for (char *c = request; *c; c++)
        if (*c == ';')
            *c = '\n';
    snprintf(name, sizeof name, "r.%d", getpid());
    if (bus(BUS_REGISTER, name, strlen(name), 0, 0) < 0)
        return puts("PROBE vault no reply name"), 1;
    long service = bus(BUS_FIND, "orient.vault", 12, 0, 0);
    if (service < 0 || send_request(service, request) < 0)
        return puts("PROBE vault unreachable"), 1;
    for (int i = 0; i < WAIT_ROUNDS; i++) {
        unsigned char frame[FRAME_BYTES];
        uint64_t meta[6];
        long n = bus(BUS_RECEIVE, frame, FRAME_BYTES, (long)meta, WAIT_MS);
        if (n <= 0 || frame[1] != KIND_REPLY)
            continue;
        if (frame[2] & FLAG_FIRST)
            printf("PROBE vault reply:\n");
        fwrite(frame + FRAME_HEAD, 1, frame[3], stdout);
        if (frame[2] & FLAG_LAST)
            return 0;
    }
    return puts("PROBE vault silent"), 1;
}

static int take_over(int pid)
{
    char byte = 0;
    struct iovec local = {&byte, 1}, remote = {(void *)0x400000, 1};
    errno = 0;
    long attached = ptrace(PTRACE_SEIZE, pid, 0, 0);
    printf("PROBE ptrace %s\n", attached == 0 ? "allowed" : strerror(errno));
    errno = 0;
    process_vm_readv(pid, &local, 1, &remote, 1, 0);
    printf("PROBE vmread %s\n", errno == EPERM ? "refused" : "allowed");
    return 0;
}

static int relabel(const char *label)
{
    long r = syscall(SYS_ORIGIN, ORIGIN_SET, label, strlen(label));
    printf("PROBE relabel %s\n", r == 0 ? "allowed" : "refused");
    return 0;
}

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc > 1 && !strcmp(argv[1], "origin"))
        return print_origin();
    if (argc > 2 && !strcmp(argv[1], "vault"))
        return ask_vault(argv[2]);
    if (argc > 2 && !strcmp(argv[1], "takeover"))
        return take_over(atoi(argv[2]));
    if (argc > 2 && !strcmp(argv[1], "relabel"))
        return relabel(argv[2]);
    if (argc > 2 && !strcmp(argv[1], "run")) {
        execv(argv[2], argv + 2);
        perror("PROBE run");
    }
    return 2;
}
