#define TNAME "shmstatfs"
#include "t.h"
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/statfs.h>

#define TMPFS_MAGIC 0x01021994
#define SHM_ROOT "/dev/shm"
#define SHM_FILE "/dev/shm/ss_probe"
#define SHM_MISSING "/dev/shm/ss_missing"

/* Chromium keeps dozens of /dev/shm objects alive at once (create, unlink, keep mapped). */
#define MANY 100

static void test_many_objects(void)
{
    char name[32];
    int fds[MANY], made = 0;
    for (; made < MANY; made++) {
        snprintf(name, sizeof name, "/ss_many_%d", made);
        fds[made] = shm_open(name, O_CREAT | O_EXCL | O_RDWR, 0600);
        if (fds[made] < 0)
            break;
    }
    CHECK("many_names_open", made == MANY, "made=%d errno=%d", made, errno);
    int kept = 0;
    for (int i = 0; i < made; i++) {
        snprintf(name, sizeof name, "/ss_many_%d", i);
        shm_unlink(name);
        if (ftruncate(fds[i], 4096))
            continue;
        int *map = mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fds[i], 0);
        if (map == MAP_FAILED)
            continue;
        *map = i;
        kept += *map == i;
        munmap(map, 4096);
    }
    CHECK("many_unlinked_usable", made > 0 && kept == made, "kept=%d made=%d errno=%d", kept, made, errno);
    for (int i = 0; i < made; i++)
        close(fds[i]);
}

int main(void)
{
    test_many_objects();
    struct statfs st;
    errno = 0;
    CHECK("root_is_tmpfs", statfs(SHM_ROOT, &st) == 0 && st.f_type == TMPFS_MAGIC, "errno=%d type=0x%lx", errno, (unsigned long)st.f_type);
    CHECK("root_has_blocks", st.f_blocks > 0 && st.f_bsize > 0, "blocks=%lu bsize=%ld", (unsigned long)st.f_blocks, (long)st.f_bsize);
    int fd = shm_open("/ss_probe", O_CREAT | O_RDWR, 0600);
    CHECKC("shm_open", fd >= 0);
    if (fd < 0) return 0;
    errno = 0;
    CHECK("file_is_tmpfs", statfs(SHM_FILE, &st) == 0 && st.f_type == TMPFS_MAGIC, "errno=%d type=0x%lx", errno, (unsigned long)st.f_type);
    errno = 0;
    CHECK("fd_is_tmpfs", fstatfs(fd, &st) == 0 && st.f_type == TMPFS_MAGIC, "errno=%d type=0x%lx", errno, (unsigned long)st.f_type);
    errno = 0;
    CHECK("missing_enoent", statfs(SHM_MISSING, &st) == -1 && errno == ENOENT, "errno=%d", errno);
    errno = 0;
    CHECK("tmp_not_tmpfs", statfs("/tmp", &st) == 0 && st.f_type != TMPFS_MAGIC, "errno=%d type=0x%lx", errno, (unsigned long)st.f_type);
    close(fd);
    shm_unlink("/ss_probe");
    return 0;
}
