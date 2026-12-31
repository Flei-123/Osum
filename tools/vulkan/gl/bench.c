/* SPDX-License-Identifier: GPL-2.0-only
 * tools/vulkan/gl/bench.c -- frame times of OpenGL ES 3 scenes that look like what browsers and games do, without a window.
 *   bench --pictures PREFIX       draws ten frames of every scene and keeps the last one in PREFIX.<scene>
 *   bench --compare PREFIX PREFIX    exit 1 when two pictures differ by more than rounding
 *   bench [scene]    "GL renderer <name>", then per scene "GL bench <scene> <ms per frame>" and "GL sum <scene> <checksum of the picture>".
 * Loads the libraries itself, so one program measures every driver the environment selects. Called by ../hwgl.sh. */
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include "calls.h"

enum { W = 1920, H = 1080, WARM = 5, LEAST_FRAMES = 10, MOST_FRAMES = 400 };
static const double SECONDS = 1.0;

typedef struct { const char *name; void (*make)(void); void (*frame)(int n); int only_picture; } Scene;

static double now(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec * 1e-9;
}

static void die(const char *what) { printf("GL error %s\n", what); exit(1); }

static void open_context(void)
{
    const PFNEGLGETPLATFORMDISPLAYEXTPROC display_of = (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
    const EGLDisplay d = display_of(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, 0);
    if (!eglInitialize(d, 0, 0)) die("eglInitialize");
    eglBindAPI(EGL_OPENGL_ES_API);
    const EGLint want[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
    const EGLContext c = eglCreateContext(d, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, want);
    if (!c || !eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, c)) die("context");
}

static GLuint shader(GLenum kind, const char *body)
{
    const char *parts[2] = { "#version 300 es\nprecision highp float;\n", body };
    const GLuint s = glCreateShader(kind);
    GLint ok = 0;
    glShaderSource(s, 2, parts, 0);
    glCompileShader(s);
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) die("shader");
    return s;
}

static GLuint program(const char *vs, const char *fs)
{
    const GLuint p = glCreateProgram();
    GLint ok = 0;
    glAttachShader(p, shader(GL_VERTEX_SHADER, vs));
    glAttachShader(p, shader(GL_FRAGMENT_SHADER, fs));
    glLinkProgram(p);
    glGetProgramiv(p, GL_LINK_STATUS, &ok);
    if (!ok) die("program");
    glUseProgram(p);
    return p;
}

static GLuint texture(int side, const void *texels)
{
    GLuint t;
    glGenTextures(1, &t);
    glBindTexture(GL_TEXTURE_2D, t);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, side, side, 0, GL_RGBA, GL_UNSIGNED_BYTE, texels);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    return t;
}

static uint32_t *noise(int side)
{
    uint32_t *p = malloc((size_t)side * (size_t)side * 4);
    for (int i = 0; i < side * side; i++) p[i] = (uint32_t)i * 2654435761u | 0x40000000u;
    return p;
}

static void renderbuffer(GLenum place, GLenum format, int samples)
{
    GLuint r;
    glGenRenderbuffers(1, &r);
    glBindRenderbuffer(GL_RENDERBUFFER, r);
    if (samples) glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, format, W, H);
    else glRenderbufferStorage(GL_RENDERBUFFER, format, W, H);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, place, GL_RENDERBUFFER, r);
}

/* color and depth; stays bound. samples: per pixel, 0 = no smoothing */
static GLuint target(int samples)
{
    GLuint f;
    glGenFramebuffers(1, &f);
    glBindFramebuffer(GL_FRAMEBUFFER, f);
    renderbuffer(GL_COLOR_ATTACHMENT0, GL_RGBA8, samples);
    renderbuffer(GL_DEPTH_ATTACHMENT, GL_DEPTH_COMPONENT24, samples);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) die("framebuffer");
    return f;
}

static GLuint screen; /* what a scene leaves its picture in */

#include "scenes.h"
#include "pictures.h"

static void checksum(const char *name, const char *prefix)
{
    uint32_t *p = malloc(W * H * 4), sum = 2166136261u;
    glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, p);
    for (int i = 0; i < W * H; i++) sum = (sum ^ p[i]) * 16777619u;
    printf("GL sum %s %08x\n", name, sum);
    if (prefix) keep_picture(prefix, name, p);
    free(p);
}

/* Waits for the frame before the last one, as a program with a swap chain does. */
static double pace(const Scene *s, int first, int frames)
{
    GLsync behind = 0;
    const double t = now();
    for (int i = 0; i < frames; i++) {
        s->frame(first + i);
        const GLsync here = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
        glFlush();
        if (behind) {
            glClientWaitSync(behind, 0, 5000000000ull);
            glDeleteSync(behind);
        }
        behind = here;
    }
    glFinish();
    glDeleteSync(behind);
    return (now() - t) / frames;
}

static void begin(const Scene *s)
{
    glDisable(GL_BLEND);
    glDisable(GL_DEPTH_TEST);
    s->make();
}

static void end(const Scene *s, const char *prefix)
{
    checksum(s->name, prefix);
    if (glGetError()) printf("GL error in %s\n", s->name);
    fflush(stdout);
}

static void draw_picture(const Scene *s, const char *prefix)
{
    begin(s);
    pace(s, 0, PICTURE_FRAMES);
    end(s, prefix);
}

static void measure(const Scene *s)
{
    begin(s);
    const double once = pace(s, 0, WARM);
    int frames = (int)(SECONDS / once);
    if (frames < LEAST_FRAMES) frames = LEAST_FRAMES;
    if (frames > MOST_FRAMES) frames = MOST_FRAMES;
    printf("GL bench %s %.3f\n", s->name, pace(s, WARM, frames) * 1000);
    s->frame(0);
    end(s, 0);
}

static int compare(const char *a, const char *b)
{
    int same = 1;
    for (size_t i = 0; i < sizeof SCENES / sizeof SCENES[0]; i++) same &= compare_pictures(a, b, SCENES[i].name);
    return !same;
}

int main(int argc, char **argv)
{
    if (argc == 4 && !strcmp(argv[1], "--compare")) return compare(argv[2], argv[3]);
    const char *prefix = argc == 3 && !strcmp(argv[1], "--pictures") ? argv[2] : 0;
    load_calls();
    open_context();
    printf("GL renderer %s | %s\n", glGetString(GL_RENDERER), glGetString(GL_VERSION));
    screen = target(0);
    glViewport(0, 0, W, H);
    for (size_t i = 0; i < sizeof SCENES / sizeof SCENES[0]; i++)
        if (prefix) draw_picture(&SCENES[i], prefix);
        else if (!SCENES[i].only_picture && (argc < 2 || !strcmp(argv[1], SCENES[i].name))) measure(&SCENES[i]);
    puts("GL DONE");
    return 0;
}
