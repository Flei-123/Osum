/* SPDX-License-Identifier: GPL-2.0-only */
#define TNAME "t_virtgpu"
#include "../unterbau/t.h"
#include <dirent.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <poll.h>
#include <sys/wait.h>
#include <unistd.h>

#define IOWR(nr, sz) ((3u << 30) | ((unsigned)(sz) << 16) | (0x64u << 8) | (nr))
#define VG_MAP 0x41
#define VG_EXEC 0x42
#define VG_GETPARAM 0x43
#define VG_CREATE 0x44
#define VG_INFO 0x45
#define VG_FROM_HOST 0x46
#define VG_TO_HOST 0x47
#define VG_WAIT 0x48
#define VG_GET_CAPS 0x49
#define FLOAT_ONE 0x3F800000u
#define SURFACE 20u
#define SIDE 64u
#define PIXEL_RED 0xFFFF0000u
#define PIXEL_BLUE 0xFF0000FFu
#define FILL 0x11223344u
#define BIND_RENDER_SAMPLER 0xAu
#define BIND_SCANOUT (1u << 18)
#define FB_FORMAT_XRGB8888 0x34325258u
#define EXEC_FENCE_FD_OUT 2u
#define CLEAR_DWORDS 9u
#define EXEC_FLAG_UNKNOWN 8u
#define PATTERN_W 96u
#define PATTERN_H 40u
#define PATTERN_BYTES (640u * PATTERN_H)
#define PATTERN_CLOBBER 0xA5u
#define COLOR_MASK 0x00FFFFFFu
#define STRESS_ROUNDS 1500u
#define STRESS_LINES 8000u
#define STRESS_FLIP_FDS 40u
#define STRESS_FLIPS_PER_FD 16u

struct drm_version { int vmaj, vmin, vpatch; size_t name_len; char *name; size_t date_len; char *date; size_t desc_len; char *desc; };
struct vg_getparam { uint64_t param, value; };
struct vg_create { uint32_t target, format, bind, width, height, depth, array_size, last_level, nr_samples, flags, bo_handle, res_handle, size, stride; };
struct vg_map { uint64_t offset; uint32_t handle, pad; };
struct vg_info { uint32_t bo_handle, res_handle, size, blob_mem; };
struct vg_xfer { uint32_t bo_handle, x, y, z, w, h, d, level, offset, stride, layer_stride; };
struct vg_wait { uint32_t handle, flags; };
struct vg_caps { uint32_t id, ver; uint64_t addr; uint32_t size, pad; };
struct vg_exec { uint32_t flags, size; uint64_t command, bo_handles; uint32_t num_bo, fence_fd, ring, stride, nin, nout; uint64_t in_sync, out_sync; };
struct card_res { uint64_t fb, crtc, conn, enc; uint32_t nfb, ncrtc, nconn, nenc, minw, maxw, minh, maxh; };
struct modeinfo { uint32_t clock; uint16_t hd, hss, hse, ht, hskew, vd, vss, vse, vt, vscan; uint32_t vrefresh, flags, type; char name[32]; };
struct get_conn { uint64_t enc_ptr, modes_ptr, props_ptr, vals_ptr; uint32_t nmodes, nprops, nenc, enc_id, conn_id, type, type_id, connection, mmw, mmh, subpixel, pad; };
struct mode_crtc { uint64_t conn_ptr; uint32_t nconn, crtc_id, fb_id, x, y, gamma, mode_valid; struct modeinfo mode; };
struct fb_cmd2 { uint32_t fb_id, width, height, format, flags, handles[4], pitches[4], offsets[4]; uint64_t modifier[4]; };
struct create_dumb { uint32_t height, width, bpp, flags, handle, pitch; uint64_t size; };

static int vio(int fd, unsigned nr, void *p, size_t sz) { return ioctl(fd, IOWR(nr, sz), p); }
#define VIO(fd, nr, p) vio(fd, nr, p, sizeof *(p))

static int slurp(const char *path, char *buf, size_t cap)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, cap - 1);
    close(fd);
    if (n < 0) return -1;
    buf[n] = 0;
    return (int)n;
}

static int ends_with(const char *s, const char *tail)
{
    size_t a = strlen(s), b = strlen(tail);
    return a >= b && strcmp(s + a - b, tail) == 0;
}

static int hexfile(const char *path, unsigned *v)
{
    char b[64];
    return slurp(path, b, sizeof b) > 0 && sscanf(b, "%x", v) == 1;
}

static void sysfs_node(unsigned minor, const char *tag, const char *devname)
{
    char p[160], b[1024], n[64];
    struct stat st;
    unsigned dom, bus, dev, fn, vendor = 0, device = 0, sv = 0, sd = 0;
    char nm[64];
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/device/drm", minor);
    snprintf(n, sizeof n, "sysfs_drm_dir_%s", tag);
    CHECKC(n, stat(p, &st) == 0 && S_ISDIR(st.st_mode));
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/device/subsystem", minor);
    snprintf(n, sizeof n, "sysfs_subsystem_pci_%s", tag);
    ssize_t l = readlink(p, b, sizeof b - 1);
    if (l > 0) b[l] = 0;
    CHECKC(n, l > 0 && ends_with(b, "/pci"), "link=%s", l > 0 ? b : "(none)");
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/device/uevent", minor);
    snprintf(n, sizeof n, "sysfs_slot_name_%s", tag);
    int ok = slurp(p, b, sizeof b) > 0 && strstr(b, "PCI_SLOT_NAME=") != NULL
        && sscanf(strstr(b, "PCI_SLOT_NAME=") + 14, "%04x:%02x:%02x.%1u", &dom, &bus, &dev, &fn) == 4;
    CHECKC(n, ok, "uevent=%s", b);
    snprintf(n, sizeof n, "sysfs_ids_%s", tag);
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/device/vendor", minor);
    ok = hexfile(p, &vendor);
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/device/device", minor);
    ok = ok && hexfile(p, &device);
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/device/subsystem_vendor", minor);
    ok = ok && hexfile(p, &sv);
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/device/subsystem_device", minor);
    ok = ok && hexfile(p, &sd);
    CHECKC(n, ok && vendor != 0 && device != 0, "vendor=%x device=%x", vendor, device);
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/uevent", minor);
    snprintf(n, sizeof n, "sysfs_devname_%s", tag);
    snprintf(nm, sizeof nm, "DEVNAME=dri/%s\n", devname);
    CHECKC(n, slurp(p, b, sizeof b) > 0 && strstr(b, nm) != NULL, "uevent=%s", b);
    snprintf(p, sizeof p, "/sys/dev/char/226:%u/device/config", minor);
    snprintf(n, sizeof n, "sysfs_config_%s", tag);
    unsigned char cfg[256];
    int fd = open(p, O_RDONLY);
    ssize_t got = fd >= 0 ? read(fd, cfg, sizeof cfg) : -1;
    if (fd >= 0) close(fd);
    CHECKC(n, got >= 64 && (unsigned)(cfg[0] | cfg[1] << 8) == vendor && (unsigned)(cfg[2] | cfg[3] << 8) == device, "got=%zd", got);
}

static void sysfs_checks(void)
{
    char b[256];
    struct stat st;
    sysfs_node(0, "card", "card0");
    sysfs_node(128, "render", "renderD128");
    int rfd = open("/dev/dri/renderD128", O_RDWR);
    int cfd = open("/dev/dri/card0", O_RDWR);
    CHECKC("sysfs_fstat_rdev_render", rfd >= 0 && fstat(rfd, &st) == 0 && S_ISCHR(st.st_mode) && major(st.st_rdev) == 226 && minor(st.st_rdev) == 128);
    CHECKC("sysfs_fstat_rdev_card", cfd >= 0 && fstat(cfd, &st) == 0 && S_ISCHR(st.st_mode) && major(st.st_rdev) == 226 && minor(st.st_rdev) == 0);
    if (rfd >= 0) close(rfd);
    if (cfd >= 0) close(cfd);
    int seen_card = 0, seen_render = 0;
    DIR *d = opendir("/sys/class/drm");
    for (struct dirent *e; d && (e = readdir(d));) {
        seen_card |= strcmp(e->d_name, "card0") == 0;
        seen_render |= strcmp(e->d_name, "renderD128") == 0;
    }
    if (d) closedir(d);
    CHECKC("sysfs_class_drm_list", seen_card && seen_render);
    CHECKC("sysfs_class_dev_file", slurp("/sys/class/drm/renderD128/dev", b, sizeof b) > 0 && strcmp(b, "226:128\n") == 0, "dev=%s", b);
    unsigned v1 = 0, v2 = 0;
    CHECKC("sysfs_class_device_vendor", hexfile("/sys/class/drm/card0/device/vendor", &v1) && hexfile("/sys/dev/char/226:0/device/vendor", &v2) && v1 == v2 && v1 != 0);
}

static int dumb_handle(int fd)
{
    struct create_dumb cd = { .height = 16, .width = 16, .bpp = 32 };
    return ioctl(fd, IOWR(0xB2, sizeof cd), &cd) == 0 ? (int)cd.handle : -1;
}

static int make_res(int fd, struct vg_create *c, uint32_t target, uint32_t format, uint32_t bind, uint32_t w, uint32_t h, uint32_t size)
{
    memset(c, 0, sizeof *c);
    c->target = target; c->format = format; c->bind = bind; c->width = w; c->height = h;
    c->depth = 1; c->array_size = 1; c->size = size; c->stride = size / h;
    return VIO(fd, VG_CREATE, c);
}

static uint32_t *map_bo(int fd, uint32_t handle, size_t bytes)
{
    struct vg_map m = { .handle = handle };
    if (VIO(fd, VG_MAP, &m)) return NULL;
    void *p = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)m.offset);
    return p == MAP_FAILED ? NULL : p;
}

static int exec_stream(int fd, const uint32_t *s, unsigned dwords, const uint32_t *bos, unsigned nbo)
{
    struct vg_exec e = { .size = dwords * 4, .command = (uintptr_t)s, .bo_handles = (uintptr_t)bos, .num_bo = nbo };
    return VIO(fd, VG_EXEC, &e);
}

static unsigned wrong_pixels(const uint32_t *px, uint32_t want)
{
    unsigned bad = 0;
    for (unsigned i = 0; i < SIDE * SIDE; i++) bad += px[i] != want;
    return bad;
}

static int pull(int fd, uint32_t handle)
{
    struct vg_xfer x = { .bo_handle = handle, .w = SIDE, .h = SIDE, .d = 1, .stride = SIDE * 4 };
    return VIO(fd, VG_FROM_HOST, &x);
}

static unsigned clear_stream(uint32_t *s, uint32_t r, uint32_t b)
{
    const uint32_t clear[CLEAR_DWORDS] = { 0x00080007, 4, r, 0, b, FLOAT_ONE, 0, 0, 0 };
    memcpy(s, clear, sizeof clear);
    return CLEAR_DWORDS;
}

static void paint(int fd, uint32_t res, uint32_t bo, uint32_t *px, const char *name, uint32_t b, uint32_t r, uint32_t want, int first)
{
    uint32_t s[CLEAR_DWORDS + 10], n = 0;
    if (first) {
        s[n++] = 0x00050801; s[n++] = SURFACE; s[n++] = res; s[n++] = 1; s[n++] = 0; s[n++] = 0;
        s[n++] = 0x00030005; s[n++] = 1; s[n++] = 0; s[n++] = SURFACE;
    }
    n += clear_stream(s + n, r, b);
    for (unsigned i = 0; i < SIDE * SIDE; i++) px[i] = FILL;
    int rc = exec_stream(fd, s, n, &bo, 1);
    int rp = rc == 0 ? pull(fd, bo) : -1;
    unsigned bad = rp == 0 ? wrong_pixels(px, want) : SIDE * SIDE;
    char label[64];
    snprintf(label, sizeof label, "vg_clear_%s", name);
    CHECKC(label, rc == 0 && rp == 0 && bad == 0, "exec=%d pull=%d wrong=%u first=%08x", rc, rp, bad, px[0]);
}

static void identity_checks(int fd, const char *tag)
{
    char name[32] = {0}, date[16] = {0}, desc[32] = {0}, label[64];
    struct drm_version v = { .name_len = 31, .name = name, .date_len = 15, .date = date, .desc_len = 31, .desc = desc };
    snprintf(label, sizeof label, "vg_version_name_%s", tag);
    CHECKC(label, ioctl(fd, IOWR(0, sizeof v), &v) == 0 && strcmp(name, "virtio_gpu") == 0, "name=%s", name);
    uint32_t value = 0;
    struct vg_getparam gp = { .param = 1, .value = (uintptr_t)&value };
    snprintf(label, sizeof label, "vg_getparam_3d_%s", tag);
    CHECKC(label, VIO(fd, VG_GETPARAM, &gp) == 0 && value == 1, "value=%u", value);
    value = 0; gp.param = 2;
    snprintf(label, sizeof label, "vg_getparam_query_fix_%s", tag);
    CHECKC(label, VIO(fd, VG_GETPARAM, &gp) == 0 && value == 1);
    gp.param = 99;
    snprintf(label, sizeof label, "vg_getparam_unknown_%s", tag);
    CHECK(label, VIO(fd, VG_GETPARAM, &gp) != 0 && errno == EINVAL, "errno=%d", errno);
}

static void caps_checks(int fd)
{
    uint32_t caps[256] = {0};
    struct vg_caps c = { .id = 2, .size = sizeof caps, .addr = (uintptr_t)caps };
    int rc = VIO(fd, VG_GET_CAPS, &c);
    if (rc != 0) { c.id = 1; rc = VIO(fd, VG_GET_CAPS, &c); }
    CHECKC("vg_get_caps", rc == 0 && caps[0] >= 1, "rc=%d first=%u", rc, caps[0]);
    struct vg_caps bad = { .id = 99, .size = sizeof caps, .addr = (uintptr_t)caps };
    CHECK("vg_get_caps_unknown_set", VIO(fd, VG_GET_CAPS, &bad) != 0 && errno == EINVAL, "errno=%d", errno);
}

static void fence_checks(int fd, uint32_t bo)
{
    uint32_t clear[CLEAR_DWORDS];
    clear_stream(clear, FLOAT_ONE, 0);
    struct vg_exec e = { .flags = EXEC_FENCE_FD_OUT, .size = sizeof clear, .command = (uintptr_t)clear, .bo_handles = (uintptr_t)&bo, .num_bo = 1, .fence_fd = -1 };
    int rc = VIO(fd, VG_EXEC, &e);
    int fence = (int)e.fence_fd;
    struct pollfd p = { .fd = fence, .events = POLLIN };
    int polled = rc == 0 && fence > 2 ? poll(&p, 1, 0) : -1;
    CHECK("vg_exec_fence_out_signaled", rc == 0 && fence > 2 && polled == 1 && (p.revents & POLLIN), "rc=%d fd=%d polled=%d revents=%x errno=%d", rc, fence, polled, p.revents, errno);
    if (rc == 0 && fence > 2) close(fence);
    struct vg_exec unknown = { .flags = EXEC_FLAG_UNKNOWN, .size = sizeof clear, .command = (uintptr_t)clear, .bo_handles = (uintptr_t)&bo, .num_bo = 1 };
    CHECK("vg_exec_unknown_flag_refused", VIO(fd, VG_EXEC, &unknown) != 0 && errno == EINVAL, "errno=%d", errno);
}

static void render_checks(int fd)
{
    struct vg_create c;
    int rc = make_res(fd, &c, 2, 1, 0xA, SIDE, SIDE, SIDE * SIDE * 4);
    CHECKC("vg_resource_create", rc == 0 && c.bo_handle != 0 && c.res_handle != 0, "rc=%d bo=%u res=%u", rc, c.bo_handle, c.res_handle);
    if (rc) return;
    struct vg_info info = { .bo_handle = c.bo_handle };
    CHECK("vg_resource_info", VIO(fd, VG_INFO, &info) == 0 && info.res_handle == c.res_handle && info.size >= SIDE * SIDE * 4, "errno=%d", errno);
    uint32_t *px = map_bo(fd, c.bo_handle, SIDE * SIDE * 4);
    CHECKC("vg_map", px != NULL);
    if (!px) return;
    struct vg_wait w = { .handle = c.bo_handle };
    CHECK("vg_wait", VIO(fd, VG_WAIT, &w) == 0, "errno=%d", errno);
    paint(fd, c.res_handle, c.bo_handle, px, "red", 0, FLOAT_ONE, PIXEL_RED, 1);
    paint(fd, c.res_handle, c.bo_handle, px, "blue", FLOAT_ONE, 0, PIXEL_BLUE, 0);
    uint32_t dummy = 0x00080007, bad = 999;
    CHECK("vg_exec_bad_handle", exec_stream(fd, &dummy, 1, &bad, 1) != 0 && errno == ENOENT, "errno=%d", errno);
    struct vg_xfer x = { .bo_handle = 999, .w = 4, .h = 4, .d = 1, .stride = 16 };
    CHECK("vg_transfer_bad_handle", VIO(fd, VG_FROM_HOST, &x) != 0 && errno == ENOENT, "errno=%d", errno);
    CHECK("vg_exec_empty_refused", exec_stream(fd, &dummy, 0, NULL, 0) != 0 && errno == EINVAL, "errno=%d", errno);
    fence_checks(fd, c.bo_handle);
    struct vg_create z;
    CHECK("vg_create_zero_size", make_res(fd, &z, 0, 64, 0x10, 16, 1, 0) != 0 && errno == EINVAL, "errno=%d", errno);
}

static int show_fb_sized(int fd, uint32_t bo, uint32_t w, uint32_t h, uint32_t pitch)
{
    uint32_t crtc = 0, conn = 0, enc = 0;
    struct card_res r = { .crtc = (uintptr_t)&crtc, .conn = (uintptr_t)&conn, .enc = (uintptr_t)&enc, .ncrtc = 1, .nconn = 1, .nenc = 1 };
    struct modeinfo m = {0};
    struct get_conn gc = { .modes_ptr = (uintptr_t)&m, .nmodes = 1 };
    struct fb_cmd2 f = { .width = w, .height = h, .format = FB_FORMAT_XRGB8888 };
    f.handles[0] = bo; f.pitches[0] = pitch;
    if (ioctl(fd, IOWR(0xA0, sizeof r), &r) || !crtc || !conn) return -1;
    gc.conn_id = conn;
    if (ioctl(fd, IOWR(0xA7, sizeof gc), &gc) || gc.nmodes != 1) return -2;
    if (ioctl(fd, IOWR(0xB8, sizeof f), &f) || !f.fb_id) return -3;
    struct mode_crtc sc = { .conn_ptr = (uintptr_t)&conn, .nconn = 1, .crtc_id = crtc, .fb_id = f.fb_id, .mode_valid = 1, .mode = m };
    return ioctl(fd, IOWR(0xA2, sizeof sc), &sc) ? -4 : 0;
}

static int show_fb(int fd, uint32_t bo)
{
    return show_fb_sized(fd, bo, SIDE, SIDE, SIDE * 4);
}

static void scanout_checks(int fd)
{
    struct vg_create c;
    int rc = make_res(fd, &c, 2, 1, BIND_RENDER_SAMPLER | BIND_SCANOUT, SIDE, SIDE, SIDE * SIDE * 4);
    uint32_t *px = rc == 0 ? map_bo(fd, c.bo_handle, SIDE * SIDE * 4) : NULL;
    CHECKC("vg_scanout_resource", px != NULL, "rc=%d errno=%d", rc, errno);
    if (!px) return;
    paint(fd, c.res_handle, c.bo_handle, px, "scan_blue", FLOAT_ONE, 0, PIXEL_BLUE, 1);
    uint32_t clear_red[CLEAR_DWORDS];
    clear_stream(clear_red, FLOAT_ONE, 0);
    int rr = exec_stream(fd, clear_red, CLEAR_DWORDS, &c.bo_handle, 1);
    CHECK("vg_scanout_host_ahead", rr == 0 && wrong_pixels(px, PIXEL_BLUE) == 0, "exec=%d first=%08x", rr, px[0]);
    int shown = show_fb(fd, c.bo_handle);
    CHECK("vg_scanout_setcrtc", shown == 0, "step=%d errno=%d", shown, errno);
    printf("\nVGT_SCANOUT_RES %u\n", c.res_handle);
}

static uint32_t pattern_pixel(unsigned x, unsigned y)
{
    unsigned r = (x * 7u + y * 3u) & 0xFFu;
    unsigned g = (x * 5u + y * 11u + 1u) & 0xFFu;
    unsigned b = (x ^ (y * 13u)) & 0xFFu;
    return 0xFF000000u | (r << 16) | (g << 8) | b;
}

static unsigned pattern_mismatches(const uint32_t *backing, uint32_t pitch, unsigned *first)
{
    unsigned bad = 0;
    for (unsigned y = 0; y < PATTERN_H; y++)
        for (unsigned x = 0; x < PATTERN_W; x++)
            if ((backing[y * (pitch / 4) + x] & COLOR_MASK) != (pattern_pixel(x, y) & COLOR_MASK)) {
                if (!bad) *first = y * PATTERN_W + x;
                bad++;
            }
    return bad;
}

static void pattern_case(int fd, uint32_t pitch, const char *tag)
{
    struct vg_create c;
    char label[64];
    int rc = make_res(fd, &c, 2, 2, BIND_RENDER_SAMPLER | BIND_SCANOUT, PATTERN_W, PATTERN_H, PATTERN_BYTES);
    uint32_t *px = rc == 0 ? map_bo(fd, c.bo_handle, PATTERN_BYTES) : NULL;
    snprintf(label, sizeof label, "vg_pattern_%s_resource", tag);
    CHECKC(label, px != NULL, "rc=%d errno=%d", rc, errno);
    if (!px) return;
    memset(px, 0, PATTERN_BYTES);
    for (unsigned y = 0; y < PATTERN_H; y++)
        for (unsigned x = 0; x < PATTERN_W; x++) px[y * (pitch / 4) + x] = pattern_pixel(x, y);
    struct vg_xfer up = { .bo_handle = c.bo_handle, .w = PATTERN_W, .h = PATTERN_H, .d = 1, .stride = pitch };
    int ru = VIO(fd, VG_TO_HOST, &up);
    snprintf(label, sizeof label, "vg_pattern_%s_upload", tag);
    CHECK(label, ru == 0, "rc=%d errno=%d", ru, errno);
    memset(px, PATTERN_CLOBBER, PATTERN_BYTES);
    int shown = show_fb_sized(fd, c.bo_handle, PATTERN_W, PATTERN_H, pitch);
    snprintf(label, sizeof label, "vg_pattern_%s_setcrtc", tag);
    CHECK(label, shown == 0, "step=%d errno=%d", shown, errno);
    unsigned first = 0, bad = shown == 0 ? pattern_mismatches(px, pitch, &first) : PATTERN_W * PATTERN_H;
    snprintf(label, sizeof label, "vg_pattern_%s_pixels_exact", tag);
    CHECK(label, shown == 0 && bad == 0, "wrong=%u first=%u got=%08x want=%08x", bad, first, px[(first / PATTERN_W) * (pitch / 4) + first % PATTERN_W], pattern_pixel(first % PATTERN_W, first / PATTERN_W));
}

static void pattern_checks(int fd)
{
    pattern_case(fd, PATTERN_W * 4, "tight");
    pattern_case(fd, 640, "padded");
}

static void reap_checks(void)
{
    int failed = 0;
    for (int round = 0; round < 40 && !failed; round++) {
        int fd = open("/dev/dri/renderD128", O_RDWR);
        if (fd < 0) { failed = 1; break; }
        for (int i = 0; i < 8 && !failed; i++) {
            struct vg_create c;
            failed = make_res(fd, &c, 0, 64, 0x10, 4096, 1, 4096) != 0;
        }
        close(fd);
    }
    CHECKC("vg_closed_fd_reaps_resources", !failed, "errno=%d", errno);
}

static unsigned paint_bad(int fd, uint32_t res, uint32_t bo, uint32_t *px, uint32_t b, uint32_t r, uint32_t want, int first)
{
    uint32_t s[CLEAR_DWORDS + 10], n = 0;
    if (first) {
        s[n++] = 0x00050801; s[n++] = SURFACE; s[n++] = res; s[n++] = 1; s[n++] = 0; s[n++] = 0;
        s[n++] = 0x00030005; s[n++] = 1; s[n++] = 0; s[n++] = SURFACE;
    }
    n += clear_stream(s + n, r, b);
    for (unsigned i = 0; i < SIDE * SIDE; i++) px[i] = FILL;
    if (exec_stream(fd, s, n, &bo, 1) != 0 || pull(fd, bo) != 0) return SIDE * SIDE;
    return wrong_pixels(px, want);
}

static void stress_printer(void)
{
    for (unsigned i = 0; i < STRESS_LINES; i++) printf("stress console line %u 0123456789012345678901234567890123456789\n", i);
    fflush(stdout);
    _exit(0);
}

static unsigned flip_round(void)
{
    int fd = open("/dev/dri/card0", O_RDWR);
    struct vg_create c;
    uint32_t *px = fd >= 0 && make_res(fd, &c, 2, 2, BIND_RENDER_SAMPLER | BIND_SCANOUT, SIDE, SIDE, SIDE * SIDE * 4) == 0 ? map_bo(fd, c.bo_handle, SIDE * SIDE * 4) : NULL;
    unsigned failed = px == NULL;
    for (unsigned i = 0; i < STRESS_FLIPS_PER_FD && !failed; i++) failed = show_fb(fd, c.bo_handle) != 0;
    if (fd >= 0) close(fd);
    return failed;
}

static void stress_painter(void)
{
    int fd = open("/dev/dri/renderD128", O_RDWR);
    struct vg_create c;
    uint32_t *px = fd >= 0 && make_res(fd, &c, 2, 2, BIND_RENDER_SAMPLER | BIND_SCANOUT, SIDE, SIDE, SIDE * SIDE * 4) == 0 ? map_bo(fd, c.bo_handle, SIDE * SIDE * 4) : NULL;
    unsigned failures = px == NULL;
    for (unsigned i = 0; i < STRESS_ROUNDS && px; i++) {
        failures += paint_bad(fd, c.res_handle, c.bo_handle, px, FLOAT_ONE, 0, PIXEL_BLUE, i == 0) != 0;
        failures += paint_bad(fd, c.res_handle, c.bo_handle, px, 0, FLOAT_ONE, PIXEL_RED, 0) != 0;
    }
    _exit(failures ? 1 : 0);
}

static pid_t stress_spawn(void (*body)(void))
{
    pid_t pid = fork();
    if (pid == 0) body();
    return pid;
}

static void stress_checks(void)
{
    pid_t printer = stress_spawn(stress_printer), painter = stress_spawn(stress_painter);
    CHECKC("vg_stress_resource", printer > 0 && painter > 0, "printer=%d painter=%d errno=%d", (int)printer, (int)painter, errno);
    unsigned failed = 0;
    for (unsigned i = 0; i < STRESS_FLIP_FDS && !failed; i++) failed = flip_round();
    int printer_status = -1, painter_status = -1;
    waitpid(printer, &printer_status, 0);
    waitpid(painter, &painter_status, 0);
    CHECK("vg_stress_paint_exact", painter_status == 0, "status=%d", painter_status);
    CHECK("vg_stress_console_finished", printer_status == 0, "status=%d", printer_status);
    CHECK("vg_stress_flips_finished", failed == 0, "failed=%u", failed);
}

static int run_checks(void)
{
    sysfs_checks();
    int rfd = open("/dev/dri/renderD128", O_RDWR);
    int cfd = open("/dev/dri/card0", O_RDWR);
    CHECKC("vg_open_render_node", rfd >= 0);
    CHECKC("vg_open_card_node", cfd >= 0);
    if (rfd >= 0) {
        identity_checks(rfd, "render");
        caps_checks(rfd);
        render_checks(rfd);
    }
    if (cfd >= 0) {
        identity_checks(cfd, "card");
        struct vg_create c;
        CHECKC("vg_resource_create_card_node", make_res(cfd, &c, 0, 64, 0x10, 4096, 1, 4096) == 0);
        int dh = dumb_handle(cfd);
        uint32_t dh32 = (uint32_t)dh, dummy = 0x00080007;
        CHECK("vg_exec_dumb_handle_refused", dh > 0 && exec_stream(cfd, &dummy, 1, &dh32, 1) != 0 && errno == ENOENT, "dh=%d errno=%d", dh, errno);
        struct vg_xfer dx = { .bo_handle = dh32, .w = 4, .h = 4, .d = 1, .stride = 16 };
        CHECK("vg_transfer_dumb_refused", VIO(cfd, VG_FROM_HOST, &dx) != 0 && errno == ENOENT, "errno=%d", errno);
        scanout_checks(cfd);
        pattern_checks(cfd);
    }
    if (rfd >= 0) close(rfd);
    if (cfd >= 0) close(cfd);
    reap_checks();
    printf("VGT_DONE\n");
    return 0;
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "stress")) {
        stress_checks();
        printf("VGT_DONE\n");
        return 0;
    }
    return run_checks();
}
