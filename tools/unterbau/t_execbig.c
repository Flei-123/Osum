/* exec argument limits, measured against Linux: 128 KiB per string, and argv + envp (strings plus pointers) within a
 * quarter of the stack limit. The program execs itself; the child compares what it received, including
 * /proc/self/cmdline and environ. Runs unchanged on a Linux host, which is the reference for every expectation. */
#define TNAME "execbig"
#include "t.h"
#include <fcntl.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/time.h>
#include <sys/wait.h>

#define STACK_LIMIT (8u << 20)
#define ARG_LIMIT (STACK_LIMIT / 4)
#define STR_MAX 131072
#define BLOCK 100000
#define ANSWER 256
#define BENCH_ROUNDS 300
#define MAX_BLOCKS 32

static const char *self;

struct shape {
    int argc_extra, envc;
    size_t arg_len, env_len;
    size_t tail_arg; /* one more argument of exactly this length, 0 = none */
};

static char *make_string(size_t len, int index)
{
    char *s = malloc(len + 1);
    if (!s)
        _exit(2);
    memset(s, 'a' + index % 26, len);
    s[len] = 0;
    return s;
}

static char *make_env(size_t len, int index)
{
    char name[24];
    size_t head = snprintf(name, sizeof name, "V%d=", index);
    size_t total = len > head ? len : head;
    char *s = make_string(total, index);
    memcpy(s, name, head);
    return s;
}

/* Reads a /proc file and reports whether it is exactly the NUL separated list. */
static int proc_matches(const char *path, char **list)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0)
        return 0;
    static char chunk[65536];
    size_t item = 0, at = 0;
    int ok = 1;
    ssize_t n;
    while (ok && (n = read(fd, chunk, sizeof chunk)) > 0) {
        for (ssize_t i = 0; i < n && ok; i++) {
            if (!list[item] || chunk[i] != list[item][at])
                ok = 0;
            else if (chunk[i] == 0) {
                item++;
                at = 0;
            } else
                at++;
        }
    }
    close(fd);
    return ok && !list[item] && at == 0;
}

static int child_report(int argc, char **argv, char **envp)
{
    size_t arg_bytes = 0, env_bytes = 0;
    int envc = 0;
    for (int i = 0; i < argc; i++)
        arg_bytes += strlen(argv[i]) + 1;
    for (; envp[envc]; envc++)
        env_bytes += strlen(envp[envc]) + 1;
    printf("argc=%d arg_bytes=%zu envc=%d env_bytes=%zu cmdline=%d environ=%d\n", argc, arg_bytes, envc, env_bytes,
           proc_matches("/proc/self/cmdline", argv), proc_matches("/proc/self/environ", envp));
    return 0;
}

/* Returns 0 and the child's answer, or the errno of execve. */
static int exec_self(char **av, char **ev, char *answer)
{
    int po[2], pe[2], err = 0;
    answer[0] = 0;
    if (pipe(po) != 0 || pipe2(pe, O_CLOEXEC) != 0)
        return errno;
    pid_t p = fork();
    if (p == 0) {
        dup2(po[1], 1);
        close(po[0]);
        close(po[1]);
        execve(self, av, ev);
        int e = errno;
        (void)!write(pe[1], &e, sizeof e);
        _exit(127);
    }
    close(po[1]);
    close(pe[1]);
    int n = 0, r, st = 0;
    while (n < ANSWER - 1 && (r = read(po[0], answer + n, ANSWER - 1 - n)) > 0)
        n += r;
    answer[n] = 0;
    if (read(pe[0], &err, sizeof err) != (ssize_t)sizeof err)
        err = 0;
    close(po[0]);
    close(pe[0]);
    waitpid(p, &st, 0);
    if (!err && (!WIFEXITED(st) || WEXITSTATUS(st) != 0))
        return -1;
    return err;
}

static void run_shape(const char *name, struct shape s, int want_err)
{
    int argc = 2 + s.argc_extra + (s.tail_arg ? 1 : 0);
    char **av = calloc(argc + 1, sizeof *av);
    char **ev = calloc(s.envc + 1, sizeof *ev);
    size_t arg_bytes = 0, env_bytes = 0;
    char answer[ANSWER], want[ANSWER];
    if (!av || !ev) {
        FAIL(name, "test program out of memory");
        return;
    }
    av[0] = "argmax";
    av[1] = "child";
    for (int i = 0; i < s.argc_extra; i++)
        av[2 + i] = make_string(s.arg_len, i);
    if (s.tail_arg)
        av[argc - 1] = make_string(s.tail_arg, 7);
    for (int i = 0; i < s.envc; i++)
        ev[i] = make_env(s.env_len, i);
    for (int i = 0; i < argc; i++)
        arg_bytes += strlen(av[i]) + 1;
    for (int i = 0; i < s.envc; i++)
        env_bytes += strlen(ev[i]) + 1;
    snprintf(want, sizeof want, "argc=%d arg_bytes=%zu envc=%d env_bytes=%zu cmdline=1 environ=1\n", argc, arg_bytes,
             s.envc, env_bytes);
    int err = exec_self(av, ev, answer);
    if (want_err)
        CHECK(name, err == want_err, "err=%d answer='%.80s'", err, answer);
    else
        CHECK(name, err == 0 && strcmp(answer, want) == 0, "err=%d answer='%.120s'", err, answer);
    for (int i = 2; i < argc; i++)
        free(av[i]);
    for (int i = 0; i < s.envc; i++)
        free(ev[i]);
    free(av);
    free(ev);
}

/* Fills argv up to `over` bytes past the exact limit Linux applies (the file name counts too). */
static struct shape at_limit(int over)
{
    int blocks = ARG_LIMIT / (BLOCK + 1);
    int argc = 2 + blocks + 1;
    size_t used = strlen(self) + 1 + strlen("argmax") + 1 + strlen("child") + 1 + (size_t)blocks * (BLOCK + 1);
    size_t room = ARG_LIMIT - 8 * (size_t)argc - used;
    struct shape s = { blocks, 0, BLOCK, 0, room - 1 + over };
    return s;
}

/* Orient's own tools read their argument page differently from a Linux program (`find -exec rm {} +` reaches them):
 * /bin/echo must print every word of a long list back. */
static void run_native_echo(const char *name, int words)
{
    char **av = calloc(words + 2, sizeof *av);
    char *ev[] = { "PATH=/bin", 0 };
    size_t cap = (size_t)words * 12 + 2, want_len = 0, got_len = 0;
    char *want = malloc(cap), *got = malloc(cap);
    int po[2], st = 0;
    if (!av || !want || !got || pipe(po) != 0) {
        FAIL(name, "test setup failed errno=%d", errno);
        return;
    }
    av[0] = "echo";
    for (int i = 0; i < words; i++) {
        av[1 + i] = malloc(12);
        if (!av[1 + i])
            _exit(2);
        snprintf(av[1 + i], 12, "w%d", i);
        want_len += snprintf(want + want_len, cap - want_len, "%s%s", i ? " " : "", av[1 + i]);
    }
    want[want_len++] = '\n';
    pid_t p = fork();
    if (p == 0) {
        dup2(po[1], 1);
        close(po[0]);
        close(po[1]);
        execve("/bin/echo", av, ev);
        _exit(127);
    }
    close(po[1]);
    ssize_t r;
    while (got_len < cap && (r = read(po[0], got + got_len, cap - got_len)) > 0)
        got_len += r;
    close(po[0]);
    waitpid(p, &st, 0);
    CHECK(name, st == 0 && got_len == want_len && !memcmp(got, want, want_len), "status=%d got=%zu want=%zu", st,
          got_len, want_len);
    for (int i = 0; i < words; i++)
        free(av[1 + i]);
    free(av);
    free(want);
    free(got);
}

static long long now_us(void)
{
    struct timeval t;
    gettimeofday(&t, 0);
    return t.tv_sec * 1000000LL + t.tv_usec;
}

static void report_exec_speed(void)
{
    char *av[] = { "argmax", "noop", 0 };
    char *ev[] = { "PATH=/bin", "HOME=/root", "TERM=dumb", 0 };
    long long start = now_us();
    for (int i = 0; i < BENCH_ROUNDS; i++) {
        pid_t p = fork();
        if (p == 0) {
            execve(self, av, ev);
            _exit(127);
        }
        waitpid(p, 0, 0);
    }
    printf("BENCH fork_exec_us=%lld\n", (now_us() - start) / BENCH_ROUNDS);
    fflush(stdout);
}

int main(int argc, char **argv, char **envp)
{
    if (argc > 1 && !strcmp(argv[1], "noop"))
        return 0;
    if (argc > 1 && !strcmp(argv[1], "child"))
        return child_report(argc, argv, envp);
    self = argv[0];
    struct rlimit lim = { STACK_LIMIT, RLIM_INFINITY };
    getrlimit(RLIMIT_STACK, &lim);
    lim.rlim_cur = STACK_LIMIT;
    CHECK("stack_limit", setrlimit(RLIMIT_STACK, &lim) == 0, "errno=%d", errno);

    run_shape("small", (struct shape){ 3, 2, 10, 20, 0 }, 0);
    run_shape("arg_4k", (struct shape){ 1, 1, 4096, 20, 0 }, 0);
    run_shape("arg_100k", (struct shape){ 1, 1, 100000, 20, 0 }, 0);
    run_shape("arg_max", (struct shape){ 1, 1, STR_MAX - 1, 20, 0 }, 0);
    run_shape("arg_over_max", (struct shape){ 1, 1, STR_MAX, 20, 0 }, E2BIG);
    run_shape("env_string_max", (struct shape){ 0, 1, 0, STR_MAX - 1, 0 }, 0);
    run_shape("env_string_over", (struct shape){ 0, 1, 0, STR_MAX, 0 }, E2BIG);
    run_shape("args_many_small", (struct shape){ 200, 1, 600, 20, 0 }, 0);
    run_shape("args_count_100", (struct shape){ 100, 1, 20, 20, 0 }, 0);
    run_shape("args_count_1000", (struct shape){ 1000, 1, 20, 20, 0 }, 0);
    run_shape("args_count_50000", (struct shape){ 50000, 1, 8, 20, 0 }, 0);
    run_shape("args_500k", (struct shape){ 50, 1, 10000, 20, 0 }, 0);
    run_shape("args_1800k", (struct shape){ 18, 1, BLOCK, 20, 0 }, 0);
    run_shape("env_count_1000", (struct shape){ 1, 1000, 8, 100, 0 }, 0);
    run_shape("env_900k", (struct shape){ 1, 9, 8, BLOCK, 0 }, 0);
    run_shape("args_env_total_ok", (struct shape){ 10, 9, BLOCK, BLOCK, 0 }, 0);
    run_shape("args_env_total_over", (struct shape){ 12, 10, BLOCK, BLOCK, 0 }, E2BIG);
    run_shape("total_at_limit", at_limit(0), 0);
    run_shape("total_one_over", at_limit(1), E2BIG);
    run_shape("count_over_bytes", (struct shape){ 300000, 0, 1, 0, 0 }, E2BIG);
    run_native_echo("native_args_100", 100);
    run_native_echo("native_args_1000", 1000);
    report_exec_speed();
    return 0;
}
