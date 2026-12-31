/* SPDX-License-Identifier: GPL-2.0-only */
/* tools/gles/tests/windows.c [SECONDS] -- windows of EGL on a Wayland desktop: size, age, order of the rows, several samples. The last window
 * stays on the screen for SECONDS, filled with four colors, so that somebody can compare the screen. */
#include "check.h"
#include "xdg-shell.h"
#include <unistd.h>
#include <wayland-client.h>
#include <wayland-egl.h>

enum { WIDTH = 800, HEIGHT = 600, RED = 0xFF0000FF, GREEN = 0xFF00FF00, BLUE = 0xFFFF0000, WHITE = 0xFFFFFFFF };

static struct wl_display *desktop;
static struct wl_compositor *compositor;
static struct xdg_wm_base *shell;
static EGLDisplay screen;
static int is_ready;

struct window { struct wl_surface *surface; struct xdg_surface *frame; struct xdg_toplevel *top; struct wl_egl_window *native; EGLSurface pixels; EGLContext context; };

static void on_global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    if (strcmp(interface, "wl_compositor") == 0)
        compositor = wl_registry_bind(registry, name, &wl_compositor_interface, 4);
    if (strcmp(interface, "xdg_wm_base") == 0)
        shell = wl_registry_bind(registry, name, &xdg_wm_base_interface, 1);
}
static void on_global_remove(void *data, struct wl_registry *registry, uint32_t name) {}
static const struct wl_registry_listener registry_calls = {on_global, on_global_remove};

static void on_ping(void *data, struct xdg_wm_base *base, uint32_t serial) { xdg_wm_base_pong(base, serial); }
static const struct xdg_wm_base_listener shell_calls = {on_ping};

static void on_configure(void *data, struct xdg_surface *frame, uint32_t serial)
{
    xdg_surface_ack_configure(frame, serial);
    is_ready = 1;
}
static const struct xdg_surface_listener frame_calls = {on_configure};

static void on_size(void *data, struct xdg_toplevel *top, int32_t w, int32_t h, struct wl_array *states) {}
static void on_close(void *data, struct xdg_toplevel *top) {}
static const struct xdg_toplevel_listener top_calls = {.configure = on_size, .close = on_close};

static EGLConfig config_with(int samples)
{
    EGLint wishes[] = {EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_RED_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_DEPTH_SIZE, 24, EGL_SAMPLES, samples, EGL_NONE};
    EGLConfig config = NULL;
    EGLint count = 0;
    eglChooseConfig(screen, wishes, &config, 1, &count);
    return config;
}

static struct window window_new(int samples)
{
    struct window w;
    EGLConfig config = config_with(samples);
    w.surface = wl_compositor_create_surface(compositor);
    w.frame = xdg_wm_base_get_xdg_surface(shell, w.surface);
    xdg_surface_add_listener(w.frame, &frame_calls, NULL);
    w.top = xdg_surface_get_toplevel(w.frame);
    xdg_toplevel_add_listener(w.top, &top_calls, NULL);
    xdg_toplevel_set_fullscreen(w.top, NULL);
    wl_surface_commit(w.surface);
    for (is_ready = 0; !is_ready;)
        wl_display_roundtrip(desktop);
    w.native = wl_egl_window_create(w.surface, WIDTH, HEIGHT);
    w.pixels = eglCreatePlatformWindowSurface(screen, config, w.native, NULL);
    w.context = eglCreateContext(screen, config, EGL_NO_CONTEXT, (EGLint[]){EGL_CONTEXT_MAJOR_VERSION, 3, EGL_NONE});
    eglMakeCurrent(screen, w.pixels, w.pixels, w.context);
    return w;
}

static void window_free(struct window *w)
{
    eglMakeCurrent(screen, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(screen, w->context);
    eglDestroySurface(screen, w->pixels);
    wl_egl_window_destroy(w->native);
    xdg_toplevel_destroy(w->top);
    xdg_surface_destroy(w->frame);
    wl_surface_destroy(w->surface);
    wl_display_roundtrip(desktop);
}

static void clear_box(int x, int y, int w, int h, uint32_t color)
{
    glEnable(GL_SCISSOR_TEST);
    glScissor(x, y, w, h);
    glClearColor((color & 255) / 255.0f, (color >> 8 & 255) / 255.0f, (color >> 16 & 255) / 255.0f, (color >> 24) / 255.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    glDisable(GL_SCISSOR_TEST);
}

static EGLint ask(struct window *w, EGLint what)
{
    EGLint x = -1;
    eglQuerySurface(screen, w->pixels, what, &x);
    return x;
}

/* four colors: from the bottom left red, green, blue, white */
static void draw_quarters(int w, int h)
{
    clear_box(0, 0, w / 2, h / 2, RED);
    clear_box(w / 2, 0, w - w / 2, h / 2, GREEN);
    clear_box(0, h / 2, w / 2, h - h / 2, BLUE);
    clear_box(w / 2, h / 2, w - w / 2, h - h / 2, WHITE);
}

static int has_quarters(int w, int h) { return pixel_at(3, 3) == RED && pixel_at(w - 3, 3) == GREEN && pixel_at(3, h - 3) == BLUE && pixel_at(w - 3, h - 3) == WHITE; }

static void test_pixels(struct window *w)
{
    GLint viewport[4];
    glGetIntegerv(GL_VIEWPORT, viewport);
    check("the viewport starts as large as the window", viewport[2] == WIDTH && viewport[3] == HEIGHT);
    draw_quarters(WIDTH, HEIGHT);
    check("pixels are read where they were drawn", has_quarters(WIDTH, HEIGHT));

    GLuint copy, into;
    glGenTextures(1, &copy);
    glBindTexture(GL_TEXTURE_2D, copy);
    glCopyTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 0, 0, WIDTH, HEIGHT, 0);
    glGenFramebuffers(1, &into);
    glBindFramebuffer(GL_FRAMEBUFFER, into);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, copy, 0);
    check("a texture that is copied from the window stands upright", has_quarters(WIDTH, HEIGHT));
    clear_box(0, 0, WIDTH, HEIGHT, 0);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, 0);
    glBlitFramebuffer(0, 0, WIDTH, HEIGHT, 0, 0, WIDTH, HEIGHT, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, into);
    check("so does one that is blitted", has_quarters(WIDTH, HEIGHT));
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    check("the window can be shown", eglSwapBuffers(screen, w->pixels));
}

/* Whatever age a picture has, it holds what was drawn that many pictures ago. */
static void test_age(struct window *w)
{
    int is_right = 1, was_reused = 0;
    for (int i = 1; i <= 12; i++) {
        int age = ask(w, EGL_BUFFER_AGE_EXT);
        if (age > 0 && age < i) {
            is_right &= pixel_at(5, 5) == (0xFF000000 | (uint32_t)(i - age));
            was_reused = 1;
        }
        clear_box(0, 0, WIDTH, HEIGHT, 0xFF000000 | i);
        is_right &= eglSwapBuffers(screen, w->pixels);
    }
    check("the age of a picture is true", is_right && was_reused);
}

static void test_damage(struct window *w)
{
    FUNCTION(PFNEGLSWAPBUFFERSWITHDAMAGEEXTPROC, eglSwapBuffersWithDamageEXT);
    clear_box(0, 0, WIDTH, HEIGHT, BLUE);
    check("only a part of a window is new", eglSwapBuffersWithDamageEXT(screen, w->pixels, (EGLint[]){10, 10, 20, 20}, 1) && eglGetError() == EGL_SUCCESS);
    eglSwapInterval(screen, 0);
    int is_right = 1;
    for (int i = 0; i < 100; i++) {
        clear_box(0, 0, WIDTH, HEIGHT, 0xFF000000 | i);
        is_right &= eglSwapBuffers(screen, w->pixels);
    }
    eglSwapInterval(screen, 1);
    check("a hundred pictures without waiting for the screen", is_right);
}

static void test_size(struct window *w)
{
    wl_egl_window_resize(w->native, 300, 200, 0, 0);
    draw_quarters(300, 200);
    check("a new size counts at once when nothing is drawn yet", ask(w, EGL_WIDTH) == 300 && ask(w, EGL_HEIGHT) == 200 && has_quarters(300, 200));
    wl_egl_window_resize(w->native, 320, 240, 0, 0);
    check("else the picture is finished first", ask(w, EGL_WIDTH) == 300 && has_quarters(300, 200));
    eglSwapBuffers(screen, w->pixels);
    check("and the next one has it, without an age", ask(w, EGL_WIDTH) == 320 && ask(w, EGL_HEIGHT) == 240 && ask(w, EGL_BUFFER_AGE_EXT) == 0);
    glEnable(GL_DEPTH_TEST);
    glClear(GL_DEPTH_BUFFER_BIT);
    draw_quarters(320, 240);
    glDisable(GL_DEPTH_TEST);
    check("with depth of the same size", has_quarters(320, 240) && glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE && glGetError() == GL_NO_ERROR);
    eglSwapBuffers(screen, w->pixels);
}

static const char *vertices = "attribute vec2 corner; void main() { gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0); }";
static const char *pixels = "#extension GL_OES_standard_derivatives : require\nprecision highp float;"
                            "void main() { gl_FragColor = vec4(gl_FragCoord.y / 600.0, dFdy(gl_FragCoord.y) * 0.5, gl_FrontFacing ? 1.0 : 0.0, 1.0); }";

static void test_shader(struct window *w)
{
    glUseProgram(program_of(vertices, pixels));
    glViewport(0, 0, WIDTH, HEIGHT);
    fill_viewport();
    uint32_t low = pixel_at(400, 60), high = pixel_at(400, 540);
    check("shaders count rows from the bottom", (low & 255) < 30 && (high & 255) > 225);
    check("and see them grow upwards, from the front", (low >> 8) == 0xFFFF80 || (low >> 8) == 0xFFFF7F);
    eglSwapBuffers(screen, w->pixels);
}

static void test_samples(void)
{
    struct window w = window_new(4);
    GLint samples = 0;
    glGetIntegerv(GL_SAMPLES, &samples);
    draw_quarters(WIDTH, HEIGHT);
    check("a window with four samples per pixel", samples == 4 && has_quarters(WIDTH, HEIGHT));
    check("can be shown as well", eglSwapBuffers(screen, w.pixels) && glGetError() == GL_NO_ERROR);
    window_free(&w);
}

int main(int count, char **words)
{
    desktop = wl_display_connect(NULL);
    if (!desktop) {
        printf("windows: there is no desktop\n");
        return 77;
    }
    struct wl_registry *registry = wl_display_get_registry(desktop);
    wl_registry_add_listener(registry, &registry_calls, NULL);
    wl_display_roundtrip(desktop);
    xdg_wm_base_add_listener(shell, &shell_calls, NULL);
    screen = eglGetPlatformDisplay(EGL_PLATFORM_WAYLAND_KHR, desktop, NULL);
    eglInitialize(screen, NULL, NULL);

    struct window w = window_new(0);
    check("a window has the size of its owner", ask(&w, EGL_WIDTH) == WIDTH && ask(&w, EGL_HEIGHT) == HEIGHT);
    test_pixels(&w);
    test_age(&w);
    test_damage(&w);
    test_shader(&w);
    test_size(&w);
    window_free(&w);
    test_samples();

    w = window_new(0);
    draw_quarters(WIDTH, HEIGHT);
    eglSwapBuffers(screen, w.pixels);
    wl_display_roundtrip(desktop);
    printf("windows: %d failed\n", failures);
    fflush(stdout);
    sleep(count > 1 ? atoi(words[1]) : 0);
    window_free(&w);
    eglTerminate(screen);
    wl_display_disconnect(desktop);
    return failures != 0;
}
