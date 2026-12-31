/* SPDX-License-Identifier: GPL-2.0-only */
/* tools/gles/tests/buffers.c -- pixels and fences that go from program to program: dma-bufs in and out, sync files. Needs an Intel GPU.
 * The buffers of "another program" come straight from the kernel, so nothing of the library has touched them. */
#include "check.h"
#include <fcntl.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

enum { WIDTH = 50, HEIGHT = 37, OFFSET = 4096, PAGE = 4096 };
#define FOURCC(a, b, c, d) ((uint32_t)(a) | (uint32_t)(b) << 8 | (uint32_t)(c) << 16 | (uint32_t)(d) << 24)

struct gem_create { uint64_t size; uint32_t handle, pad; };
struct prime_handle { uint32_t handle, flags; int32_t fd; };
struct buffer_sync { uint64_t flags; };
#define GEM_CREATE _IOWR('d', 0x5b, struct gem_create)
#define HANDLE_TO_FD _IOWR('d', 0x2d, struct prime_handle)
#define BUFFER_SYNC _IOW('b', 0, struct buffer_sync)
enum { SYNC_READ = 1, SYNC_WRITE = 2, SYNC_END = 4 };

static EGLDisplay screen;
static PFNGLEGLIMAGETARGETTEXTURE2DOESPROC show_in_texture;

/* a buffer nobody else knows, and its bytes */
static int buffer_new(size_t bytes, uint8_t **map)
{
    static int card = -1;
    if (card < 0)
        card = open("/dev/dri/renderD128", O_RDWR | O_CLOEXEC);
    struct gem_create made = {.size = (bytes + PAGE - 1) / PAGE * PAGE};
    struct prime_handle out = {.flags = O_CLOEXEC | O_RDWR};
    if (ioctl(card, GEM_CREATE, &made) != 0)
        return -1;
    out.handle = made.handle;
    if (ioctl(card, HANDLE_TO_FD, &out) != 0)
        return -1;
    *map = mmap(NULL, made.size, PROT_READ | PROT_WRITE, MAP_SHARED, out.fd, 0);
    return *map == MAP_FAILED ? -1 : out.fd;
}

static void touch(int fd, uint64_t flags)
{
    struct buffer_sync sync = {flags};
    ioctl(fd, BUFFER_SYNC, &sync);
}

static EGLImage import(uint32_t code, int width, int height, int fd, int offset, int pitch, const uint64_t *modifier)
{
    EGLint list[] = {EGL_WIDTH, width, EGL_HEIGHT, height, EGL_LINUX_DRM_FOURCC_EXT, (EGLint)code, EGL_DMA_BUF_PLANE0_FD_EXT, fd, EGL_DMA_BUF_PLANE0_OFFSET_EXT, offset,
                     EGL_DMA_BUF_PLANE0_PITCH_EXT, pitch, EGL_NONE, 0, EGL_NONE, 0, EGL_NONE};
    if (modifier) {
        list[12] = EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT;
        list[13] = (EGLint)*modifier;
        list[14] = EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT;
        list[15] = (EGLint)(*modifier >> 32);
    }
    FUNCTION(PFNEGLCREATEIMAGEKHRPROC, eglCreateImageKHR);
    return eglCreateImageKHR(screen, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, NULL, list);
}

static void draw_into(EGLImage image, int width, int height)
{
    GLuint texture, into;
    glGenTextures(1, &texture);
    glBindTexture(GL_TEXTURE_2D, texture);
    show_in_texture(GL_TEXTURE_2D, image);
    glGenFramebuffers(1, &into);
    glBindFramebuffer(GL_FRAMEBUFFER, into);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
    glViewport(0, 0, width, height);
}

/* how white-ish red, half green, no blue, full alpha looks in memory; mask: bits that count */
struct pixels { const char *name; uint32_t code; int bytes; uint64_t value, mask; };
static const struct pixels formats[] = {
    {"ARGB8888", FOURCC('A', 'R', '2', '4'), 4, 0xFFFF8000, 0xFFFFFFFF},   {"XRGB8888", FOURCC('X', 'R', '2', '4'), 4, 0xFFFF8000, 0x00FFFFFF},
    {"ABGR8888", FOURCC('A', 'B', '2', '4'), 4, 0xFF0080FF, 0xFFFFFFFF},   {"XBGR8888", FOURCC('X', 'B', '2', '4'), 4, 0xFF0080FF, 0x00FFFFFF},
    {"RGB565", FOURCC('R', 'G', '1', '6'), 2, 0xFC00, 0xF81F},             {"ARGB2101010", FOURCC('A', 'R', '3', '0'), 4, 0xFFF80000, 0xFFF003FF},
    {"XRGB2101010", FOURCC('X', 'R', '3', '0'), 4, 0xFFF80000, 0x3FF003FF}, {"ABGR2101010", FOURCC('A', 'B', '3', '0'), 4, 0xC00003FF, 0xFFF003FF},
    {"XBGR2101010", FOURCC('X', 'B', '3', '0'), 4, 0xC00003FF, 0x3FF003FF}, {"R8", FOURCC('R', '8', ' ', ' '), 1, 0xFF, 0xFF},
    {"GR88", FOURCC('G', 'R', '8', '8'), 2, 0x80FF, 0xFFFF},               {"R16", FOURCC('R', '1', '6', ' '), 2, 0xFFFF, 0xFFFF},
    {"GR1616", FOURCC('G', 'R', '3', '2'), 4, 0x8080FFFF, 0xF000FFFF},     {"ABGR16161616F", FOURCC('A', 'B', '4', 'H'), 8, 0x3C00000038043C00, 0xFFFFFFFFFF00FFFF},
    {"XBGR16161616F", FOURCC('X', 'B', '4', 'H'), 8, 0x3C00000038043C00, 0x0000FFFFFF00FFFF},
};

static uint64_t load(const uint8_t *at, int bytes)
{
    uint64_t x = 0;
    memcpy(&x, at, bytes);
    return x;
}

/* The GPU draws into rows of another program, then reads what that one writes there. */
static void test_format(const struct pixels *p)
{
    int pitch = (WIDTH * p->bytes + 63) / 64 * 64 + 64, is_right = 1;
    uint8_t *map;
    int fd = buffer_new(OFFSET + (size_t)pitch * HEIGHT, &map);
    EGLImage image = import(p->code, WIDTH, HEIGHT, fd, OFFSET, pitch, NULL);
    char name[100];
    draw_into(image, WIDTH, HEIGHT);
    glClearColor(1, 128 / 255.0f, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glFlush();
    touch(fd, SYNC_READ | SYNC_WRITE);
    for (int y = 0; y < HEIGHT; y++)
        for (int x = 0; x < WIDTH; x++)
            is_right &= ((load(map + OFFSET + y * pitch + x * p->bytes, p->bytes) ^ p->value) & p->mask) == 0;
    is_right &= map[OFFSET - 1] == 0 && map[OFFSET + WIDTH * p->bytes] == 0;
    snprintf(name, sizeof name, "%s: the picture lies where it belongs", p->name);
    check(name, image != EGL_NO_IMAGE && is_right);

    memset(map + OFFSET + 5 * pitch + 7 * p->bytes, 0, p->bytes);
    touch(fd, SYNC_READ | SYNC_WRITE | SYNC_END);
    snprintf(name, sizeof name, "%s: pixels of the other program are read", p->name);
    uint32_t seen = pixel_at(7, 5), beside = pixel_at(8, 5);
    check(name, (seen & 0xFF) == 0 && (beside & 0xFF) == 0xFF && glGetError() == GL_NO_ERROR);
    eglDestroyImage(screen, image);
    munmap(map, OFFSET + (size_t)pitch * HEIGHT);
    close(fd);
}

static void test_export(void)
{
    FUNCTION(PFNEGLEXPORTDMABUFIMAGEQUERYMESAPROC, eglExportDMABUFImageQueryMESA);
    FUNCTION(PFNEGLEXPORTDMABUFIMAGEMESAPROC, eglExportDMABUFImageMESA);
    static uint32_t pixels[HEIGHT][WIDTH];
    for (int y = 0; y < HEIGHT; y++)
        for (int x = 0; x < WIDTH; x++)
            pixels[y][x] = 0xFF000000 | x << 8 | y;
    GLuint texture;
    glGenTextures(1, &texture);
    glBindTexture(GL_TEXTURE_2D, texture);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, WIDTH, HEIGHT, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    EGLImage image = eglCreateImage(screen, eglGetCurrentContext(), EGL_GL_TEXTURE_2D, (EGLClientBuffer)(uintptr_t)texture, NULL);
    int code = 0, planes = 0, fd = -1;
    EGLint pitch = 0, offset = 0;
    EGLuint64KHR modifier = 1;
    check("a texture can go out", eglExportDMABUFImageQueryMESA(screen, image, &code, &planes, &modifier) && eglExportDMABUFImageMESA(screen, image, &fd, &pitch, &offset));
    check("its kind is known", code == (int)FOURCC('A', 'B', '2', '4') && planes == 1 && fd >= 0 && pitch >= WIDTH * 4);
    EGLImage again = import(code, WIDTH, HEIGHT, fd, offset, pitch, &modifier);
    close(fd);
    draw_into(again, WIDTH, HEIGHT);
    static uint32_t back[HEIGHT][WIDTH];
    glReadPixels(0, 0, WIDTH, HEIGHT, GL_RGBA, GL_UNSIGNED_BYTE, back);
    check("and come in again", again != EGL_NO_IMAGE && memcmp(pixels, back, sizeof back) == 0);
    glClearColor(0, 0, 1, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    draw_into(image, WIDTH, HEIGHT);
    check("both are the same memory", pixel_at(20, 20) == 0xFFFF0000);
    eglDestroyImage(screen, image);
    eglDestroyImage(screen, again);
}

static void test_questions(void)
{
    FUNCTION(PFNEGLQUERYDMABUFFORMATSEXTPROC, eglQueryDmaBufFormatsEXT);
    FUNCTION(PFNEGLQUERYDMABUFMODIFIERSEXTPROC, eglQueryDmaBufModifiersEXT);
    EGLint codes[100], count = 0, has = 0, orders = 0;
    EGLuint64KHR modifiers[10];
    eglQueryDmaBufFormatsEXT(screen, 100, codes, &count);
    for (size_t i = 0; i < sizeof formats / sizeof *formats; i++)
        for (int k = 0; k < count; k++)
            has += codes[k] == (EGLint)formats[i].code;
    check("every kind of pixels is on the list", has == count && count == sizeof formats / sizeof *formats);
    check("rows are always possible", eglQueryDmaBufModifiersEXT(screen, formats[0].code, 10, modifiers, NULL, &orders) && orders > 0 && modifiers[orders - 1] == 0);
    uint8_t *map;
    int fd = buffer_new(PAGE, &map);
    check("a buffer that is too small is refused", import(formats[0].code, 640, 480, fd, 0, 2560, NULL) == EGL_NO_IMAGE);
    check("so is a row that is too short", import(formats[0].code, 16, 16, fd, 0, 32, NULL) == EGL_NO_IMAGE);
    check("so are pixels nobody knows", import(FOURCC('N', 'O', 'N', 'E'), 16, 16, fd, 0, 64, NULL) == EGL_NO_IMAGE && eglGetError() == EGL_BAD_MATCH);
    close(fd);
}

static int is_done(int fd, int milliseconds)
{
    struct pollfd entry = {.fd = fd, .events = POLLIN};
    return poll(&entry, 1, milliseconds) == 1 && entry.revents & POLLIN;
}

static void test_fences(void)
{
    FUNCTION(PFNEGLCREATESYNCKHRPROC, eglCreateSyncKHR);
    FUNCTION(PFNEGLDUPNATIVEFENCEFDANDROIDPROC, eglDupNativeFenceFDANDROID);
    glClear(GL_COLOR_BUFFER_BIT);
    EGLSyncKHR sync = eglCreateSyncKHR(screen, EGL_SYNC_NATIVE_FENCE_ANDROID, NULL);
    int fd = eglDupNativeFenceFDANDROID(screen, sync);
    EGLAttrib kind = 0;
    eglGetSyncAttrib(screen, sync, EGL_SYNC_TYPE, &kind);
    check("a fence goes out as a file", sync != EGL_NO_SYNC && fd >= 0 && kind == EGL_SYNC_NATIVE_FENCE_ANDROID);
    check("which says when the work is done", is_done(fd, 5000));
    EGLSyncKHR theirs = eglCreateSyncKHR(screen, EGL_SYNC_NATIVE_FENCE_ANDROID, (EGLint[]){EGL_SYNC_NATIVE_FENCE_FD_ANDROID, fd, EGL_NONE});
    check("a file comes in as a fence", theirs != EGL_NO_SYNC && eglWaitSync(screen, theirs, 0) && eglClientWaitSync(screen, theirs, 0, EGL_FOREVER) == EGL_CONDITION_SATISFIED);
    int copy = eglDupNativeFenceFDANDROID(screen, theirs);
    check("it can go on to the next program", copy >= 0 && copy != fd);
    eglDestroySync(screen, sync);
    eglDestroySync(screen, theirs);
    check("the fence closes its file", fcntl(fd, F_GETFD) < 0 && fcntl(copy, F_GETFD) >= 0);
    glFinish();
    sync = eglCreateSyncKHR(screen, EGL_SYNC_NATIVE_FENCE_ANDROID, NULL);
    check("without any work it is done at once", is_done(eglDupNativeFenceFDANDROID(screen, sync), 1000));
}

int main(void)
{
    screen = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    eglInitialize(screen, NULL, NULL);
    eglMakeCurrent(screen, EGL_NO_SURFACE, EGL_NO_SURFACE, eglCreateContext(screen, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, (EGLint[]){EGL_CONTEXT_MAJOR_VERSION, 3, EGL_NONE}));
    show_in_texture = (PFNGLEGLIMAGETARGETTEXTURE2DOESPROC)eglGetProcAddress("glEGLImageTargetTexture2DOES");
    if (!strstr(eglQueryString(screen, EGL_EXTENSIONS), "EGL_EXT_image_dma_buf_import")) {
        printf("buffers: there is no GPU\n");
        return 77;
    }
    for (size_t i = 0; i < sizeof formats / sizeof *formats; i++)
        test_format(&formats[i]);
    test_export();
    test_questions();
    test_fences();
    printf("buffers: %d failed\n", failures);
    return failures != 0;
}
