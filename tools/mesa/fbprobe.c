#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <stdio.h>

typedef unsigned int u32;
typedef void (*gen_fn)(int, u32 *);
typedef void (*bind_fn)(u32, u32);
typedef void (*storage_fn)(u32, u32, int, int);
typedef void (*rbfb_fn)(u32, u32, u32, u32);
typedef void (*texfb_fn)(u32, u32, u32, u32, int);
typedef u32 (*status_fn)(u32);
typedef void (*teximage_fn)(u32, int, int, int, int, int, u32, u32, const void *);
typedef u32 (*error_fn)(void);

enum {
    FRAMEBUFFER = 0x8D40, RENDERBUFFER = 0x8D41, COLOR_ATTACHMENT0 = 0x8CE0, DEPTH_ATTACHMENT = 0x8D00,
    STENCIL_ATTACHMENT = 0x8D20, DEPTH_STENCIL_ATTACHMENT = 0x821A, TEXTURE_2D = 0x0DE1, COMPLETE = 0x8CD5,
    RGBA = 0x1908, UNSIGNED_BYTE = 0x1401
};

struct rb_case {
    const char *name;
    u32 format;
    u32 attachment;
};

static const struct rb_case RB_CASES[] = {
    {"RGB565", 0x8D62, COLOR_ATTACHMENT0},
    {"RGBA4", 0x8056, COLOR_ATTACHMENT0},
    {"RGB5_A1", 0x8057, COLOR_ATTACHMENT0},
    {"RGB8", 0x8051, COLOR_ATTACHMENT0},
    {"RGBA8", 0x8058, COLOR_ATTACHMENT0},
    {"RGB10_A2", 0x8059, COLOR_ATTACHMENT0},
    {"SRGB8_ALPHA8", 0x8C43, COLOR_ATTACHMENT0},
    {"R8", 0x8229, COLOR_ATTACHMENT0},
    {"RG8", 0x822B, COLOR_ATTACHMENT0},
    {"RGBA16F", 0x881A, COLOR_ATTACHMENT0},
    {"RGBA32F", 0x8814, COLOR_ATTACHMENT0},
    {"DEPTH16", 0x81A5, DEPTH_ATTACHMENT},
    {"DEPTH24", 0x81A6, DEPTH_ATTACHMENT},
    {"DEPTH32F", 0x8CAC, DEPTH_ATTACHMENT},
    {"STENCIL8", 0x8D48, STENCIL_ATTACHMENT},
    {"DEPTH24_STENCIL8", 0x88F0, DEPTH_STENCIL_ATTACHMENT},
    {"DEPTH32F_STENCIL8", 0x8CAD, DEPTH_STENCIL_ATTACHMENT},
};

static void *proc(const char *name)
{
    return (void *)eglGetProcAddress(name);
}

int main(void)
{
    PFNEGLGETPLATFORMDISPLAYEXTPROC get_display = (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
    EGLDisplay display = get_display(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    EGLint major, minor;
    if (!eglInitialize(display, &major, &minor))
        return 1;
    eglBindAPI(EGL_OPENGL_ES_API);
    EGLConfig config;
    EGLint count;
    const EGLint config_attribs[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_SURFACE_TYPE, 0, EGL_NONE};
    if (!eglChooseConfig(display, config_attribs, &config, 1, &count) || count < 1)
        return 2;
    const EGLint context_attribs[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 0, EGL_NONE};
    EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, context_attribs);
    if (context == EGL_NO_CONTEXT || !eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context))
        return 3;
    gen_fn gen_fbo = proc("glGenFramebuffers"), gen_rb = proc("glGenRenderbuffers"), gen_tex = proc("glGenTextures");
    bind_fn bind_fbo = proc("glBindFramebuffer"), bind_rb = proc("glBindRenderbuffer"), bind_tex = proc("glBindTexture");
    storage_fn storage = proc("glRenderbufferStorage");
    rbfb_fn attach_rb = proc("glFramebufferRenderbuffer");
    texfb_fn attach_tex = proc("glFramebufferTexture2D");
    status_fn status = proc("glCheckFramebufferStatus");
    teximage_fn teximage = proc("glTexImage2D");
    error_fn get_error = proc("glGetError");
    const unsigned char *(*get_string)(u32) = proc("glGetString");
    printf("FBPROBE renderer=\"%s\" version=\"%s\"\n", get_string(0x1F01), get_string(0x1F02));
    u32 fbo;
    gen_fbo(1, &fbo);
    bind_fbo(FRAMEBUFFER, fbo);
    for (unsigned i = 0; i < sizeof(RB_CASES) / sizeof(RB_CASES[0]); i++) {
        u32 rb;
        gen_rb(1, &rb);
        bind_rb(RENDERBUFFER, rb);
        get_error();
        storage(RENDERBUFFER, RB_CASES[i].format, 64, 64);
        u32 storage_error = get_error();
        attach_rb(FRAMEBUFFER, RB_CASES[i].attachment, RENDERBUFFER, rb);
        printf("FBPROBE renderbuffer %-18s storage_error=0x%x status=0x%x%s\n", RB_CASES[i].name, storage_error, status(FRAMEBUFFER), status(FRAMEBUFFER) == COMPLETE ? " complete" : "");
        attach_rb(FRAMEBUFFER, RB_CASES[i].attachment, RENDERBUFFER, 0);
    }
    int max_size = 0;
    ((void (*)(u32, int *))proc("glGetIntegerv"))(0x84E8, &max_size);
    printf("FBPROBE max_renderbuffer_size=%d\n", max_size);
    static const u32 SIZE_FORMATS[] = {0x8D62, 0x8058};
    static const int SIZES[] = {256, 1024, 2048, 4096, 8192, 16384, 0};
    for (unsigned f = 0; f < 2; f++) {
        for (unsigned s = 0; s < sizeof(SIZES) / sizeof(SIZES[0]); s++) {
            int size = SIZES[s] ? SIZES[s] : max_size;
            u32 rb;
            gen_rb(1, &rb);
            bind_rb(RENDERBUFFER, rb);
            get_error();
            storage(RENDERBUFFER, SIZE_FORMATS[f], size, size);
            u32 storage_error = get_error();
            attach_rb(FRAMEBUFFER, COLOR_ATTACHMENT0, RENDERBUFFER, rb);
            printf("FBPROBE size format=0x%x %dx%d storage_error=0x%x status=0x%x\n", SIZE_FORMATS[f], size, size, storage_error, status(FRAMEBUFFER));
            attach_rb(FRAMEBUFFER, COLOR_ATTACHMENT0, RENDERBUFFER, 0);
        }
    }
    u32 tex;
    gen_tex(1, &tex);
    bind_tex(TEXTURE_2D, tex);
    teximage(TEXTURE_2D, 0, 0x8058, 64, 64, 0, RGBA, UNSIGNED_BYTE, NULL);
    attach_tex(FRAMEBUFFER, COLOR_ATTACHMENT0, TEXTURE_2D, tex, 0);
    printf("FBPROBE texture RGBA8 status=0x%x\n", status(FRAMEBUFFER));
    return 0;
}
