// Fills a fresh mkntfs image with the cases of tools/windrive (written by libntfs-3g, not by our own code).
// usage: mkvol <image> <files in /many> <dir for the expected contents>
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <sys/stat.h>
#include <ntfs-3g/volume.h>
#include <ntfs-3g/dir.h>
#include <ntfs-3g/attrib.h>
#include <ntfs-3g/inode.h>
#include <ntfs-3g/unistr.h>
#include <ntfs-3g/layout.h>

static ntfs_volume *vol;

static void die(const char *what)
{
    perror(what);
    exit(1);
}

static ntfs_inode *make(ntfs_inode *parent, const char *name, mode_t type)
{
    ntfschar *wide = NULL;
    int len = ntfs_mbstoucs(name, &wide);
    if (len < 0)
        die(name);
    ntfs_inode *ni = ntfs_create(parent, 0, wide, len, type);
    if (!ni)
        die(name);
    free(wide);
    return ni;
}

static void put(ntfs_attr *na, int64_t at, const void *data, int64_t len)
{
    if (ntfs_attr_pwrite(na, at, len, data) != len)
        die("pwrite");
}

static ntfs_attr *open_data(ntfs_inode *ni)
{
    ntfs_attr *na = ntfs_attr_open(ni, AT_DATA, AT_UNNAMED, 0);
    if (!na)
        die("open data");
    return na;
}

static void file(ntfs_inode *dir, const char *name, const void *data, size_t len)
{
    ntfs_inode *ni = make(dir, name, S_IFREG);
    ntfs_attr *na = open_data(ni);
    if (len)
        put(na, 0, data, len);
    if (ni->flags & FILE_ATTR_COMPRESSED)
        ntfs_attr_pclose(na);
    ntfs_attr_close(na);
    ntfs_inode_close(ni);
}

static void fill(unsigned char *p, size_t len, uint32_t seed)
{
    for (size_t i = 0; i < len; i++) {
        seed = seed * 1103515245u + 12345u;
        p[i] = seed >> 16;
    }
}

static void save(const char *dir, const char *name, const void *data, size_t len)
{
    char path[512];
    snprintf(path, sizeof path, "%s/%s", dir, name);
    FILE *f = fopen(path, "wb");
    if (!f || fwrite(data, 1, len, f) != len)
        die(path);
    fclose(f);
}

// A reparse point with the given tag; `extra` are Windows attribute bits on top.
static void reparse(ntfs_inode *parent, const char *name, mode_t type, uint32_t tag, uint32_t extra)
{
    ntfs_inode *ni = make(parent, name, type);
    unsigned char point[16] = {0};
    memcpy(point, &tag, 4);
    point[4] = 8;
    if (ntfs_attr_add(ni, AT_REPARSE_POINT, AT_UNNAMED, 0, point, sizeof point))
        die("reparse");
    ni->flags |= cpu_to_le32(0x400 | extra);
    NInoFileNameSetDirty(ni);
    NInoSetDirty(ni);
    ntfs_inode_close(ni);
}

// Two files grown in turns, so that neither gets long runs.
static void fragmented(ntfs_inode *root, const char *out)
{
    enum { CHUNK = 4096, CHUNKS = 700 };
    ntfs_inode *a = make(root, "frag.bin", S_IFREG), *b = make(root, "frag2.bin", S_IFREG);
    ntfs_attr *da = open_data(a), *db = open_data(b);
    unsigned char *all = malloc((size_t)CHUNK * CHUNKS);
    fill(all, (size_t)CHUNK * CHUNKS, 7);
    for (int i = 0; i < CHUNKS; i++) {
        put(da, (int64_t)i * CHUNK, all + (size_t)i * CHUNK, CHUNK);
        put(db, (int64_t)i * CHUNK, all, CHUNK);
    }
    ntfs_attr_close(da);
    ntfs_attr_close(db);
    ntfs_inode_close(a);
    ntfs_inode_close(b);
    save(out, "frag.bin", all, (size_t)CHUNK * CHUNKS);
    free(all);
}

// Larger than 4 GiB: data at the start, a mark behind 5 GiB, a hole between.
static void huge(ntfs_inode *root)
{
    ntfs_inode *ni = make(root, "huge.bin", S_IFREG);
    ntfs_attr *na = open_data(ni);
    static unsigned char block[65536];
    fill(block, sizeof block, 11);
    put(na, 0, block, sizeof block);
    put(na, 5LL << 30, "END-OF-5-GIB", 12);
    ntfs_attr_close(na);
    ntfs_inode_close(ni);
}

static void compressed(ntfs_inode *root, const char *out)
{
    ntfs_inode *dir = make(root, "comp", S_IFDIR);
    dir->flags |= FILE_ATTR_COMPRESSED;
    enum { LEN = 300000 };
    unsigned char *text = malloc(LEN);
    for (int i = 0; i < LEN; i++)
        text[i] = "the quick brown fox jumps over the lazy dog. "[i % 45] + (i / 5000) % 3;
    fill(text + 100000, 70000, 5); // stored plain inside a compressed file
    memset(text + 200000, 0, 70000);
    file(dir, "text.txt", text, LEN);
    save(out, "text.txt", text, LEN);
    free(text);
    ntfs_inode_close(dir);
}

static void names(ntfs_inode *root)
{
    ntfs_inode *dir = make(root, "\xc3\x84\xc3\x96\xc3\x9c \xc3\xa4\xc3\xb6\xc3\xbc\xc3\x9f Zo\xc3\xab", S_IFDIR);
    char longname[512] = "";
    for (int i = 0; i < 40; i++)
        strcat(longname, "\xc3\xb6lang");
    strcat(longname, ".txt");
    file(dir, longname, "long name\n", 10);
    ntfs_inode_close(dir);
}

int main(int argc, char **argv)
{
    if (argc != 4) {
        fprintf(stderr, "usage: mkvol <image> <files in /many> <outdir>\n");
        return 1;
    }
    ntfs_set_locale();
    vol = ntfs_mount(argv[1], 0);
    if (!vol)
        die("mount");
    NVolSetCompression(vol);
    ntfs_inode *root = ntfs_inode_open(vol, FILE_root);

    int files = atoi(argv[2]);
    file(root, "hello.txt", "hello windows\n", 14);
    if (files == 0) { // the small volume that goes behind BitLocker
        enum { DATA = 3 * 1024 * 1024 };
        unsigned char *data = malloc(DATA);
        fill(data, DATA, 9);
        file(root, "data.bin", data, DATA);
        save(argv[3], "data.bin", data, DATA);
        free(data);
        ntfs_inode_close(root);
        ntfs_umount(vol, 0);
        return 0;
    }
    names(root);

    ntfs_inode *many = make(root, "many", S_IFDIR);
    for (int i = 0; i < files; i++) {
        char name[32], body[32];
        snprintf(name, sizeof name, "f%05d.txt", i);
        snprintf(body, sizeof body, "%d\n", i);
        file(many, name, body, strlen(body));
    }
    ntfs_inode_close(many);

    fragmented(root, argv[3]);
    huge(root);
    compressed(root, argv[3]);

    enum { BIG = 32 * 1024 * 1024 };
    unsigned char *big = malloc(BIG);
    fill(big, BIG, 3);
    file(root, "big.bin", big, BIG);
    save(argv[3], "big.bin", big, BIG);
    free(big);

    reparse(root, "cloud.txt", S_IFREG, 0x9000001A, 0x400000);
    reparse(root, "wof.exe", S_IFREG, 0x80000017, 0);
    reparse(root, "junction", S_IFDIR, 0xA0000003, 0);
    file(root, "hiberfil.sys", "HIBR\0\0\0\0", 8);

    ntfs_inode_close(root);
    ntfs_umount(vol, 0);
    return 0;
}
