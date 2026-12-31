/* SPDX-License-Identifier: GPL-2.0-only */
/* tools/gles/tests/gbm.c -- libgbm: buffers in rows and in tiles, for the CPU, for OpenGL and for other programs. Needs an Intel GPU. */
#include "check.h"
#include <fcntl.h>
#include <gbm.h>
#include <unistd.h>

enum { WIDTH = 70, HEIGHT = 41 };
static const uint64_t TILES = 0x0100000000000002;

static struct gbm_device *card;
static EGLDisplay screen;

static uint32_t pattern(int x, int y) { return 0xFF000000 | x << 16 | y << 8 | (x ^ y); }

static void fill(struct gbm_bo *bo)
{
    uint32_t pitch;
    void *loan = NULL;
    uint8_t *rows = gbm_bo_map(bo, 0, 0, WIDTH, HEIGHT, GBM_BO_TRANSFER_WRITE, &pitch, &loan);
    for (int y = 0; rows && y < HEIGHT; y++)
        for (int x = 0; x < WIDTH; x++)
            ((uint32_t *)(rows + y * pitch))[x] = pattern(x, y);
    gbm_bo_unmap(bo, loan);
}

/* a part from the middle */
static int holds_pattern(struct gbm_bo *bo)
{
    enum { X = 13, Y = 7, W = 40, H = 30 };
    uint32_t pitch;
    void *loan = NULL;
    int is_right = 1;
    uint8_t *rows = gbm_bo_map(bo, X, Y, W, H, GBM_BO_TRANSFER_READ, &pitch, &loan);
    for (int y = 0; rows && y < H; y++)
        for (int x = 0; x < W; x++)
            is_right &= ((uint32_t *)(rows + y * pitch))[x] == pattern(X + x, Y + y);
    gbm_bo_unmap(bo, loan);
    return rows && is_right;
}

static void bind_image(EGLImage image)
{
    FUNCTION(PFNGLEGLIMAGETARGETTEXTURE2DOESPROC, glEGLImageTargetTexture2DOES);
    GLuint texture, into;
    glGenTextures(1, &texture);
    glBindTexture(GL_TEXTURE_2D, texture);
    glEGLImageTargetTexture2DOES(GL_TEXTURE_2D, image);
    glGenFramebuffers(1, &into);
    glBindFramebuffer(GL_FRAMEBUFFER, into);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
}

static void test_buffer(const char *kind, struct gbm_bo *bo, uint64_t modifier)
{
    char name[100];
#define CHECK(text, is_right) (snprintf(name, sizeof name, "%s: %s", kind, text), check(name, is_right))
    CHECK("the buffer is what was asked for", bo && gbm_bo_get_modifier(bo) == modifier && gbm_bo_get_width(bo) == WIDTH && gbm_bo_get_bpp(bo) == 32 && gbm_bo_get_stride(bo) >= WIDTH * 4);
    if (!bo)
        return;
    fill(bo);
    CHECK("the CPU reads what it wrote", holds_pattern(bo));

    struct gbm_import_fd_modifier_data data = {WIDTH, HEIGHT, gbm_bo_get_format(bo), 1, {gbm_bo_get_fd(bo)}, {gbm_bo_get_stride(bo)}, {gbm_bo_get_offset(bo, 0)}, modifier};
    struct gbm_bo *again = gbm_bo_import(card, GBM_BO_IMPORT_FD_MODIFIER, &data, 0);
    CHECK("it comes back through a descriptor", again && gbm_bo_get_handle(again).u32 == gbm_bo_get_handle(bo).u32 && holds_pattern(again));
    gbm_bo_destroy(again);
    close(data.fds[0]);
    CHECK("and stays when the second one goes", holds_pattern(bo));

    EGLImage image = eglCreateImage(screen, EGL_NO_CONTEXT, EGL_NATIVE_PIXMAP_KHR, (EGLClientBuffer)bo, NULL);
    bind_image(image);
    uint32_t seen = pixel_at(20, 11), want = pattern(20, 11);
    CHECK("OpenGL reads it", image != EGL_NO_IMAGE && (seen & 0xFF) == (want >> 16 & 0xFF) && (seen >> 8 & 0xFF) == (want >> 8 & 0xFF) && (seen >> 16 & 0xFF) == (want & 0xFF));
    glClearColor(1, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glFlush();
    uint32_t pitch;
    void *loan;
    uint32_t *pixel = gbm_bo_map(bo, 69, 40, 1, 1, GBM_BO_TRANSFER_READ, &pitch, &loan);
    CHECK("and the CPU what OpenGL drew", pixel && *pixel == 0xFFFF0000);
    gbm_bo_unmap(bo, loan);
    eglDestroyImage(screen, image);
    gbm_bo_destroy(bo);
}

static int calls;
static void on_free(struct gbm_bo *bo, void *data) { calls += *(int *)data; }

static void test_rest(void)
{
    static int five = 5;
    struct gbm_bo *bo = gbm_bo_create(card, 64, 64, GBM_FORMAT_ARGB8888, GBM_BO_USE_CURSOR | GBM_BO_USE_WRITE);
    static uint32_t cursor[64 * 64] = {[65] = 0xFF123456};
    check("a cursor can be written in one go", gbm_bo_get_stride(bo) == 256 && gbm_bo_write(bo, cursor, sizeof cursor) == 0);
    uint32_t pitch;
    void *loan;
    uint32_t *pixel = gbm_bo_map(bo, 1, 1, 1, 1, GBM_BO_TRANSFER_READ, &pitch, &loan);
    check("and is there", pixel && *pixel == 0xFF123456);
    gbm_bo_unmap(bo, loan);
    gbm_bo_set_user_data(bo, &five, on_free);
    gbm_bo_destroy(bo);
    check("the owner hears when a buffer goes", calls == 5);
    check("impossible sizes are refused", !gbm_bo_create(card, 0, 5, GBM_FORMAT_ARGB8888, 0) && !gbm_bo_create(card, 100000, 5, GBM_FORMAT_ARGB8888, 0));
    check("so are unknown pixels", !gbm_bo_create(card, 5, 5, 0x12345678, 0) && !gbm_device_is_format_supported(card, 0x12345678, 0));
    struct gbm_format_name_desc text;
    check("a format has a name", strcmp(gbm_format_get_name(GBM_FORMAT_XRGB8888, &text), "XR24") == 0);
}

static void test_device(void)
{
    FUNCTION(PFNEGLQUERYDISPLAYATTRIBEXTPROC, eglQueryDisplayAttribEXT);
    FUNCTION(PFNEGLQUERYDEVICESTRINGEXTPROC, eglQueryDeviceStringEXT);
    EGLAttrib device = 0;
    check("the display names its device", eglQueryDisplayAttribEXT(screen, EGL_DEVICE_EXT, &device) && device);
    const char *node = eglQueryDeviceStringEXT((EGLDeviceEXT)device, EGL_DRM_RENDER_NODE_FILE_EXT);
    const char *primary = eglQueryDeviceStringEXT((EGLDeviceEXT)device, EGL_DRM_DEVICE_FILE_EXT);
    printf("     %s %s\n", node ? node : "-", primary ? primary : "-");
    check("the device names its files", node && access(node, F_OK) == 0 && primary && access(primary, F_OK) == 0);
}

int main(void)
{
    card = gbm_create_device(open("/dev/dri/renderD128", O_RDWR | O_CLOEXEC));
    if (!card) {
        printf("gbm: there is no GPU\n");
        return 77;
    }
    screen = eglGetDisplay((EGLNativeDisplayType)card);
    check("a display on libgbm", screen == eglGetPlatformDisplay(EGL_PLATFORM_GBM_KHR, card, NULL) && eglInitialize(screen, NULL, NULL));
    eglMakeCurrent(screen, EGL_NO_SURFACE, EGL_NO_SURFACE, eglCreateContext(screen, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, (EGLint[]){EGL_CONTEXT_MAJOR_VERSION, 3, EGL_NONE}));
    test_buffer("rows", gbm_bo_create_with_modifiers2(card, WIDTH, HEIGHT, GBM_FORMAT_ARGB8888, (uint64_t[]){0}, 1, GBM_BO_USE_RENDERING), 0);
    test_buffer("tiles", gbm_bo_create_with_modifiers(card, WIDTH, HEIGHT, GBM_FORMAT_ARGB8888, (uint64_t[]){0, TILES}, 2), TILES);
    test_rest();
    test_device();
    printf("gbm: %d failed\n", failures);
    return failures != 0;
}
