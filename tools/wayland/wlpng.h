/* SPDX-License-Identifier: GPL-2.0-only
 * tools/wayland/wlpng.h -- the image/png clipboard probes of wlin.c (included by wlin.c, header-only on purpose: the other gates
 * build wlin.c on its own).
 *
 * The "image" is a deterministic pattern of PNG_LEN octets (not a real PNG: wayd treats the bytes as opaque). It is bigger than
 * a pipe (64 KiB) and than the 192 octets a clipboard item keeps inline, so the whole chunked path is used. Every probe prints
 * the length and the FNV-1a 64 hash of what it moved; input.sh compares them with the pattern's hash computed on the host.
 *
 *   png_native_set()   F1: put the pattern into the system clipboard with the bus system call (segment + set, as xfer.set does)
 *   png_native_get()   F2: read the image of the system clipboard back the same way (inline head + segment reads)
 *   png_write(fd)      F3 (source side): answer wl_data_source.send(image/png) with the pattern
 *   png_receive(o)     the paste side: offer.receive(image/png) and hash the stream
 */
#include <stdint.h>

#define PNG_LEN 300000u
#define PNG_MIME "image/png"
#define BUS_SEGNEW 7
#define BUS_SET 10
#define BUS_GET 11
#define BUS_SEGIO 26
#define BUS_INLINE 192
#define MIME_PNG_MASK 8
#define MIME_PNG_TYPEPLUS 4 /* ctz(MIME_PNG) + 1, shifted into the selector by << 16 */

static unsigned char png_pat[PNG_LEN];

static uint64_t fnv_step(uint64_t h, const unsigned char *p, size_t n)
{
    size_t i;
    for (i = 0; i < n; i++)
        h = (h ^ p[i]) * 0x100000001b3ull;
    return h;
}
#define FNV_START 0xcbf29ce484222325ull

static void png_fill_pattern(void)
{
    uint32_t i;
    for (i = 0; i < PNG_LEN; i++)
        png_pat[i] = (unsigned char)(i * 131u + (i >> 8) * 7u + 13u);
}

static void png_native_set(void)
{
    long id, w, r;
    png_fill_pattern();
    id = syscall(SYS_OSUM_BUS, BUS_SEGNEW, (PNG_LEN + 4095) / 4096, 0, 0, 0, 0);
    w = syscall(SYS_OSUM_BUS, BUS_SEGIO, id | (1 << 8), 0, png_pat, PNG_LEN, 0);
    r = syscall(SYS_OSUM_BUS, BUS_SET, MIME_PNG_MASK, png_pat, PNG_LEN, (id + 1), 0);
    say("png native set len=%u fnv=%016llx seg=%ld write=%ld r=%ld", PNG_LEN,
        (unsigned long long)fnv_step(FNV_START, png_pat, PNG_LEN), id, w, r);
}

static void png_native_get(void)
{
    unsigned char head[BUS_INLINE], chunk[4096];
    uint64_t meta[6] = { 0 };
    uint64_t h = FNV_START, done = 0, len;
    long r = syscall(SYS_OSUM_BUS, BUS_GET, MIME_PNG_TYPEPLUS << 16, head, BUS_INLINE, meta, 0);
    if (r < 0) {
        say("png native get none r=%ld", r);
        return;
    }
    len = meta[4];
    if (meta[3] == 0) {
        h = fnv_step(h, head, len);
    } else {
        while (done < len) {
            uint64_t part = len - done < sizeof chunk ? len - done : sizeof chunk;
            if (syscall(SYS_OSUM_BUS, BUS_SEGIO, meta[3] - 1, done, chunk, part, 0) < 0)
                break;
            h = fnv_step(h, chunk, part);
            done += part;
        }
    }
    say("png native get len=%llu fnv=%016llx", (unsigned long long)len, (unsigned long long)h);
}

/* the source side: the pipe is blocking, wayd drains it chunk by chunk */
static void png_write(int fd)
{
    size_t done = 0;
    png_fill_pattern();
    while (done < PNG_LEN) {
        ssize_t n = write(fd, png_pat + done, PNG_LEN - done);
        if (n <= 0)
            break;
        done += n;
    }
    close(fd);
    say("source send mime=" PNG_MIME " wrote=%zu", done);
}

static int png_offered_in(char offered[][64], int n)
{
    int i;
    for (i = 0; i < n; i++)
        if (!strcmp(offered[i], PNG_MIME))
            return 1;
    return 0;
}

#define PNG_PASTE_SECONDS 15
static void png_receive(struct wl_data_offer *o)
{
    int fds[2];
    unsigned char chunk[4096];
    uint64_t h = FNV_START, len = 0;
    time_t t0;
    if (pipe(fds) < 0) {
        say("png paste=no pipe");
        return;
    }
    wl_data_offer_receive(o, PNG_MIME, fds[1]);
    close(fds[1]);
    wl_display_flush(g_dpy);
    fcntl(fds[0], F_SETFL, O_NONBLOCK);
    t0 = time(NULL);
    for (;;) {
        ssize_t n = read(fds[0], chunk, sizeof chunk);
        if (n > 0) {
            h = fnv_step(h, chunk, n);
            len += n;
        } else if (n == 0 || errno != EAGAIN) {
            break;
        } else {
            usleep(5000);
        }
        if (time(NULL) - t0 >= PNG_PASTE_SECONDS)
            break;
    }
    close(fds[0]);
    say("png paste len=%llu fnv=%016llx", (unsigned long long)len, (unsigned long long)h);
}
