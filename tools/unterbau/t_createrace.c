/* SPDX-License-Identifier: GPL-2.0-only
 * Threads creating the same name at once (node's recursive mkdir): the losers get EEXIST, never ENOSPC, and
 * open(O_CREAT) without O_EXCL succeeds for all of them. */
#define TNAME "createrace"
#include "t.h"
#include <fcntl.h>
#include <pthread.h>
#include <sys/stat.h>

#define THREADS 4
#define ROUNDS 200 /* about 3 inodes a round, the test image has a few thousand */
#define BASE "/tmp/createrace"

static pthread_barrier_t gate;
static int made[ROUNDS], wrong_mkdir, wrong_open;

static void *racer(void *arg)
{
    (void)arg;
    for (int i = 0; i < ROUNDS; i++) {
        char top[64], dir[96], file[64];
        snprintf(top, sizeof top, BASE "/r%d", i);
        snprintf(dir, sizeof dir, BASE "/r%d/User", i);
        snprintf(file, sizeof file, BASE "/f%d", i);
        pthread_barrier_wait(&gate);
        if (mkdir(top, 0755) != 0 && errno != EEXIST)
            __atomic_store_n(&wrong_mkdir, errno, __ATOMIC_SEQ_CST);
        if (mkdir(dir, 0755) == 0)
            __atomic_add_fetch(&made[i], 1, __ATOMIC_SEQ_CST);
        else if (errno != EEXIST)
            __atomic_store_n(&wrong_mkdir, errno, __ATOMIC_SEQ_CST);
        pthread_barrier_wait(&gate);
        int fd = open(file, O_CREAT | O_WRONLY, 0644);
        if (fd < 0)
            __atomic_store_n(&wrong_open, errno, __ATOMIC_SEQ_CST);
        else
            close(fd);
    }
    return 0;
}

int main(void)
{
    mkdir("/tmp", 0777);
    mkdir(BASE, 0755);
    pthread_barrier_init(&gate, 0, THREADS);
    pthread_t t[THREADS];
    for (int i = 0; i < THREADS; i++)
        pthread_create(&t[i], 0, racer, 0);
    for (int i = 0; i < THREADS; i++)
        pthread_join(t[i], 0);
    int bad = 0;
    for (int i = 0; i < ROUNDS; i++)
        bad += made[i] != 1;
    CHECK("mkdir_losers_get_eexist", wrong_mkdir == 0, "errno %d", wrong_mkdir);
    CHECK("mkdir_has_one_winner", bad == 0, "%d of %d rounds", bad, ROUNDS);
    CHECK("open_creat_all_succeed", wrong_open == 0, "errno %d", wrong_open);
    return 0;
}
