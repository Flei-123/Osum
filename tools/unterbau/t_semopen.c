/* Named POSIX semaphores and shared memory in /dev/shm, the way python multiprocessing uses them. musl builds a
 * semaphore as a temporary file that it maps, link()s to the final name and unlinks. Runs unchanged on a Linux host. */
#define TNAME "semopen"
#include "t.h"
#include <dirent.h>
#include <fcntl.h>
#include <semaphore.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>

#define SEM_NAME "/orient-sem-test"
#define SHM_NAME "/orient-shm-test"
#define SHM_SIZE 65536

static int leftovers(void)
{
    DIR *d = opendir("/dev/shm");
    int n = 0;
    struct dirent *e;
    if (!d)
        return -1;
    while ((e = readdir(d)))
        n += strncmp(e->d_name, "tmp-", 4) == 0;
    closedir(d);
    return n;
}

static void check_cross_process(sem_t *s)
{
    int st = 0, value = -1;
    pid_t p = fork();
    if (p == 0) {
        sem_t *other = sem_open(SEM_NAME, 0);
        _exit(other == SEM_FAILED || sem_post(other) != 0);
    }
    waitpid(p, &st, 0);
    CHECK("post_from_child", st == 0 && sem_getvalue(s, &value) == 0 && value == 2, "status=%d value=%d errno=%d", st,
          value, errno);
    p = fork();
    if (p == 0)
        _exit(sem_wait(s) != 0 || sem_wait(s) != 0 || sem_wait(s) != 0);
    usleep(100000);
    int early = waitpid(p, &st, WNOHANG) == p;
    sem_post(s);
    if (!early)
        waitpid(p, &st, 0);
    CHECK("wait_wakes_child", !early && st == 0, "early=%d status=%d", early, st);
}

static void check_semaphores(void)
{
    sem_unlink(SEM_NAME);
    sem_t *s = sem_open(SEM_NAME, O_CREAT, 0600, 1);
    CHECK("create", s != SEM_FAILED, "errno=%d", errno);
    if (s == SEM_FAILED)
        return;
    sem_t *again = sem_open(SEM_NAME, O_CREAT, 0600, 5);
    CHECK("reopen", again == s, "errno=%d same=%d", errno, again == s);
    errno = 0;
    CHECK("excl_exists", sem_open(SEM_NAME, O_CREAT | O_EXCL, 0600, 1) == SEM_FAILED && errno == EEXIST, "errno=%d",
          errno);
    check_cross_process(s);
    CHECK("unlink", sem_unlink(SEM_NAME) == 0, "errno=%d", errno);
    errno = 0;
    CHECK("gone", sem_open(SEM_NAME, 0) == SEM_FAILED && errno == ENOENT, "errno=%d", errno);
    sem_close(again);
    sem_close(s);
    sem_t *x = sem_open(SEM_NAME, O_CREAT | O_EXCL, 0600, 0);
    CHECK("create_exclusive", x != SEM_FAILED, "errno=%d", errno);
    if (x != SEM_FAILED) {
        sem_unlink(SEM_NAME);
        sem_close(x);
    }
    CHECK("no_tmp_files", leftovers() == 0, "left=%d", leftovers());
}

static void check_shm(void)
{
    int fd = shm_open(SHM_NAME, O_CREAT | O_EXCL | O_RDWR, 0600);
    CHECK("shm_open", fd >= 0, "errno=%d", errno);
    if (fd < 0)
        return;
    int sized = ftruncate(fd, SHM_SIZE) == 0;
    char *m = mmap(0, SHM_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    CHECK("shm_map", sized && m != MAP_FAILED, "sized=%d errno=%d", sized, errno);
    if (m != MAP_FAILED) {
        int st = 0;
        pid_t p = fork();
        if (p == 0) {
            int other = shm_open(SHM_NAME, O_RDWR, 0600);
            char *o = mmap(0, SHM_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, other, 0);
            if (other < 0 || o == MAP_FAILED)
                _exit(1);
            o[SHM_SIZE - 1] = 'c';
            _exit(0);
        }
        waitpid(p, &st, 0);
        CHECK("shm_shared", st == 0 && m[SHM_SIZE - 1] == 'c', "status=%d byte=%d", st, m[SHM_SIZE - 1]);
        munmap(m, SHM_SIZE);
    }
    close(fd);
    CHECK("shm_unlink", shm_unlink(SHM_NAME) == 0, "errno=%d", errno);
}

int main(void)
{
    check_semaphores();
    check_shm();
    return 0;
}
