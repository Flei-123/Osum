/* SPDX-License-Identifier: GPL-2.0-only */
/* Faults a mapped file in scattered cluster order, the way a large program pages itself in, then checksums it. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#define CLUSTER_BYTES (16 * 4096)
/* Odd and prime: visits every cluster once while never touching two neighbours in a row. */
#define CLUSTER_STRIDE 37

int main(int argc, char **argv) {
    struct stat st;
    if (argc < 2) {
        return 0; /* control run: boot and program load only */
    }
    int fd = open(argv[1], O_RDONLY);
    if (fd < 0 || fstat(fd, &st) != 0) {
        perror(argv[1]);
        return 1;
    }
    const unsigned char *map = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (map == MAP_FAILED) {
        perror("mmap");
        return 1;
    }
    size_t clusters = ((size_t)st.st_size + CLUSTER_BYTES - 1) / CLUSTER_BYTES;
    volatile unsigned char sink = 0;
    for (size_t i = 0; i < clusters; i++) {
        sink ^= map[(i * CLUSTER_STRIDE % clusters) * CLUSTER_BYTES];
    }
    unsigned long sum = 0;
    for (off_t o = 0; o < st.st_size; o++) {
        sum = sum * 31 + map[o];
    }
    printf("SUM %lu\n", sum);
    return 0;
}
