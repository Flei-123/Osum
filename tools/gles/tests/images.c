/* SPDX-License-Identifier: GPL-2.0-only */
/* tools/gles/tests/images.c -- EGLImage: textures and renderbuffers of two contexts that show the same pixels. Runs with and without a GPU;
 * what other programs get is in buffers.c. */
#include "check.h"

enum { SIDE = 16, RED = 0xFF0000FF, GREEN = 0xFF00FF00, BLUE = 0xFFFF0000 };

static EGLDisplay screen;
static EGLContext first, second;
static PFNGLEGLIMAGETARGETTEXTURE2DOESPROC show_in_texture;
static PFNGLEGLIMAGETARGETRENDERBUFFERSTORAGEOESPROC show_in_renderbuffer;

static void use(EGLContext context) { eglMakeCurrent(screen, EGL_NO_SURFACE, EGL_NO_SURFACE, context); }

static GLuint texture_of(GLenum kind)
{
    GLuint name;
    glGenTextures(1, &name);
    glBindTexture(kind, name);
    if (kind != GL_TEXTURE_EXTERNAL_OES)
        glTexParameteri(kind, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    return name;
}

/* the lower half in one color, the upper one in another */
static void paint(GLenum target, uint32_t low, uint32_t high)
{
    uint32_t pixels[SIDE * SIDE];
    for (int i = 0; i < SIDE * SIDE; i++)
        pixels[i] = i < SIDE * SIDE / 2 ? low : high;
    glTexImage2D(target, 0, GL_RGBA, SIDE, SIDE, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

static GLuint framebuffer_for(GLenum target, GLuint texture)
{
    GLuint name;
    glGenFramebuffers(1, &name);
    glBindFramebuffer(GL_FRAMEBUFFER, name);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, target, texture, 0);
    glViewport(0, 0, SIDE, SIDE);
    return name;
}

static int holds(uint32_t low, uint32_t high) { return pixel_at(3, 2) == low && pixel_at(12, 13) == high; }

static void clear_to(float red, float green, float blue)
{
    glClearColor(red, green, blue, 1);
    glClear(GL_COLOR_BUFFER_BIT);
}

static EGLImage image_of(EGLContext context, EGLenum kind, GLuint name) { return eglCreateImage(screen, context, kind, (EGLClientBuffer)(uintptr_t)name, NULL); }

static void test_texture(void)
{
    use(first);
    GLuint source = texture_of(GL_TEXTURE_2D);
    paint(GL_TEXTURE_2D, RED, GREEN);
    EGLImage image = image_of(first, EGL_GL_TEXTURE_2D, source);
    check("an image from a texture", image != EGL_NO_IMAGE);

    use(second);
    GLuint target = texture_of(GL_TEXTURE_2D);
    show_in_texture(GL_TEXTURE_2D, image);
    framebuffer_for(GL_TEXTURE_2D, target);
    check("another context sees the texture", glGetError() == GL_NO_ERROR && holds(RED, GREEN));
    clear_to(0, 0, 1);
    glFlush();

    use(first);
    framebuffer_for(GL_TEXTURE_2D, source);
    check("what the other context draws comes back", holds(BLUE, BLUE));
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, SIDE, 1, GL_RGBA, GL_UNSIGNED_BYTE, (uint32_t[SIDE]){0});

    use(second);
    check("so do pixels that are uploaded", pixel_at(3, 0) == 0 && pixel_at(3, 1) == BLUE);
    paint(GL_TEXTURE_2D, GREEN, GREEN);
    check("new pixels of the whole texture replace it", holds(GREEN, GREEN));

    use(first);
    check("and leave the other one alone", pixel_at(3, 1) == BLUE);
    paint(GL_TEXTURE_2D, RED, RED);
    glGenerateMipmap(GL_TEXTURE_2D);
    check("a texture that was shared can change its size again", glGetError() == GL_NO_ERROR && holds(RED, RED));
    eglDestroyImage(screen, image);
}

static void test_life(void)
{
    use(first);
    GLuint source = texture_of(GL_TEXTURE_2D);
    paint(GL_TEXTURE_2D, GREEN, BLUE);
    EGLImage image = image_of(first, EGL_GL_TEXTURE_2D, source);
    use(second);
    GLuint target = texture_of(GL_TEXTURE_2D);
    show_in_texture(GL_TEXTURE_2D, image);
    use(first);
    glDeleteTextures(1, &source);
    check("an image can be destroyed", eglDestroyImage(screen, image) && !eglDestroyImage(screen, image) && eglGetError() == EGL_BAD_PARAMETER);
    use(second);
    framebuffer_for(GL_TEXTURE_2D, target);
    check("the pixels stay as long as a texture shows them", holds(GREEN, BLUE));
}

static void test_cube(void)
{
    use(first);
    GLuint source = texture_of(GL_TEXTURE_CUBE_MAP);
    for (int face = 0; face < 6; face++)
        paint(GL_TEXTURE_CUBE_MAP_POSITIVE_X + face, face == 4 ? RED : GREEN, face == 4 ? BLUE : GREEN);
    EGLImage image = image_of(first, EGL_GL_TEXTURE_CUBE_MAP_POSITIVE_Z, source);
    use(second);
    GLuint target = texture_of(GL_TEXTURE_2D);
    show_in_texture(GL_TEXTURE_2D, image);
    framebuffer_for(GL_TEXTURE_2D, target);
    check("one side of a cube is a texture", holds(RED, BLUE));
    clear_to(1, 0, 0);
    GLuint copy = texture_of(GL_TEXTURE_2D);
    glCopyTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 0, 0, SIDE, SIDE, 0);
    framebuffer_for(GL_TEXTURE_2D, copy);
    check("a copy of it is right", holds(RED, RED));
    use(first);
    framebuffer_for(GL_TEXTURE_CUBE_MAP_POSITIVE_Z, source);
    check("drawing to it changes that side", holds(RED, RED));
    framebuffer_for(GL_TEXTURE_CUBE_MAP_NEGATIVE_Z, source);
    check("and no other one", holds(GREEN, GREEN));
    eglDestroyImage(screen, image);
}

static void test_layer(void)
{
    use(first);
    GLuint source = texture_of(GL_TEXTURE_3D);
    glTexImage3D(GL_TEXTURE_3D, 0, GL_RGBA8, SIDE, SIDE, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    GLuint into;
    glGenFramebuffers(1, &into);
    glBindFramebuffer(GL_FRAMEBUFFER, into);
    glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, source, 0, 2);
    clear_to(0, 1, 0);
    EGLImage image = eglCreateImage(screen, first, EGL_GL_TEXTURE_3D, (EGLClientBuffer)(uintptr_t)source, (EGLAttrib[]){EGL_GL_TEXTURE_ZOFFSET, 2, EGL_NONE});
    GLuint target = texture_of(GL_TEXTURE_2D);
    show_in_texture(GL_TEXTURE_2D, image);
    framebuffer_for(GL_TEXTURE_2D, target);
    check("a layer of a volume is a texture", holds(GREEN, GREEN));
    eglDestroyImage(screen, image);
}

static void test_renderbuffer(void)
{
    use(first);
    GLuint source;
    glGenRenderbuffers(1, &source);
    glBindRenderbuffer(GL_RENDERBUFFER, source);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIDE, SIDE);
    EGLImage image = image_of(first, EGL_GL_RENDERBUFFER, source);
    GLuint into;
    glGenFramebuffers(1, &into);
    glBindFramebuffer(GL_FRAMEBUFFER, into);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, source);
    clear_to(1, 0, 0);
    glFlush();

    use(second);
    GLuint target;
    glGenRenderbuffers(1, &target);
    glBindRenderbuffer(GL_RENDERBUFFER, target);
    show_in_renderbuffer(GL_RENDERBUFFER, image);
    GLint width;
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_WIDTH, &width);
    glGenFramebuffers(1, &into);
    glBindFramebuffer(GL_FRAMEBUFFER, into);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, target);
    check("a renderbuffer of another context", width == SIDE && glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE && holds(RED, RED));
    eglDestroyImage(screen, image);
}

static const char *old_vertices = "attribute vec2 corner; varying vec2 at; void main() { at = corner; gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0); }";
static const char *old_pixels = "#extension GL_OES_EGL_image_external : require\nprecision mediump float; varying vec2 at; uniform samplerExternalOES picture;"
                                "void main() { gl_FragColor = texture2D(picture, at); }";
static const char *new_vertices = "#version 300 es\nin vec2 corner; out vec2 at; void main() { at = corner; gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0); }";
static const char *new_pixels = "#version 300 es\n#extension GL_OES_EGL_image_external_essl3 : require\nprecision mediump float; in vec2 at; out vec4 color;"
                                "uniform samplerExternalOES picture; void main() { color = vec4(texture(picture, at).rgb, float(textureSize(picture, 0).x) / 16.0); }";

static void draw_external(const char *vertices, const char *pixels)
{
    glUseProgram(program_of(vertices, pixels));
    GLuint result = texture_of(GL_TEXTURE_2D);
    paint(GL_TEXTURE_2D, 0, 0);
    framebuffer_for(GL_TEXTURE_2D, result);
    fill_viewport();
}

static void test_external(void)
{
    use(first);
    GLuint source = texture_of(GL_TEXTURE_2D);
    paint(GL_TEXTURE_2D, RED, GREEN);
    EGLImage image = image_of(first, EGL_GL_TEXTURE_2D, source);
    use(second);
    GLint bound, filter;
    GLuint target = texture_of(GL_TEXTURE_EXTERNAL_OES);
    show_in_texture(GL_TEXTURE_EXTERNAL_OES, image);
    glGetIntegerv(GL_TEXTURE_BINDING_EXTERNAL_OES, &bound);
    glGetTexParameteriv(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MIN_FILTER, &filter);
    check("an external texture starts without smaller levels", bound == (GLint)target && filter == GL_LINEAR && glGetError() == GL_NO_ERROR);
    draw_external(old_vertices, old_pixels);
    check("shaders of version 1.00 read it", holds(RED, GREEN));
    draw_external(new_vertices, new_pixels);
    check("shaders of version 3.00 read it", holds(RED, GREEN));
    glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_WRAP_S, GL_REPEAT);
    check("it cannot repeat", glGetError() == GL_INVALID_ENUM);
    glTexImage2D(GL_TEXTURE_EXTERNAL_OES, 0, GL_RGBA, SIDE, SIDE, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    check("nor get pixels of its own", glGetError() == GL_INVALID_ENUM);
    glBindTexture(GL_TEXTURE_EXTERNAL_OES, 0);
    draw_external(old_vertices, old_pixels);
    check("without a picture it is black", holds(0xFF000000, 0xFF000000));
    eglDestroyImage(screen, image);
}

static void test_mistakes(void)
{
    use(first);
    GLuint empty = texture_of(GL_TEXTURE_2D);
    check("no image from a texture without pixels", image_of(first, EGL_GL_TEXTURE_2D, empty) == EGL_NO_IMAGE && eglGetError() == EGL_BAD_PARAMETER);
    check("nor without a context", image_of(EGL_NO_CONTEXT, EGL_GL_TEXTURE_2D, empty) == EGL_NO_IMAGE && eglGetError() == EGL_BAD_CONTEXT);
    show_in_texture(GL_TEXTURE_2D, (EGLImage)(uintptr_t)4711);
    check("a wrong image does no harm", glGetError() == GL_INVALID_VALUE);
    glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, SIDE, SIDE);
    EGLImage image = image_of(first, EGL_GL_TEXTURE_2D, empty);
    show_in_texture(GL_TEXTURE_2D, image);
    check("a texture that is fixed stays what it is", image != EGL_NO_IMAGE && glGetError() == GL_INVALID_OPERATION);
    show_in_texture(GL_TEXTURE_3D, image);
    check("only flat textures show images", glGetError() == GL_INVALID_ENUM);
}

static EGLContext context_new(void) { return eglCreateContext(screen, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, (EGLint[]){EGL_CONTEXT_MAJOR_VERSION, 3, EGL_NONE}); }

int main(void)
{
    screen = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    eglInitialize(screen, NULL, NULL);
    first = context_new();
    second = context_new();
    show_in_texture = (PFNGLEGLIMAGETARGETTEXTURE2DOESPROC)eglGetProcAddress("glEGLImageTargetTexture2DOES");
    show_in_renderbuffer = (PFNGLEGLIMAGETARGETRENDERBUFFERSTORAGEOESPROC)eglGetProcAddress("glEGLImageTargetRenderbufferStorageOES");
    test_texture();
    test_life();
    test_cube();
    test_layer();
    test_renderbuffer();
    test_external();
    test_mistakes();
    eglDestroyContext(screen, second);
    use(EGL_NO_CONTEXT);
    printf("images: %d failed\n", failures);
    return failures != 0;
}
