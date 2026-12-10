#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <stdio.h>
#include <string.h>

typedef const unsigned char *(*get_string_fn)(unsigned int);
typedef const unsigned char *(*get_stringi_fn)(unsigned int, unsigned int);
typedef void (*get_integerv_fn)(unsigned int, int *);

enum { GL_VENDOR = 0x1F00, GL_RENDERER = 0x1F01, GL_VERSION = 0x1F02, GL_EXTENSIONS = 0x1F03, GL_NUM_EXTENSIONS = 0x821D, GL_SHADING_LANGUAGE_VERSION = 0x8B8C };

struct variant {
    const char *name;
    EGLenum api;
    EGLint renderable;
    EGLint major;
    EGLint minor;
    int core;
};

static const struct variant VARIANTS[] = {
    {"gles2", EGL_OPENGL_ES_API, EGL_OPENGL_ES2_BIT, 2, 0, 0},
    {"gles3", EGL_OPENGL_ES_API, EGL_OPENGL_ES3_BIT, 3, 0, 0},
    {"gles32", EGL_OPENGL_ES_API, EGL_OPENGL_ES3_BIT, 3, 2, 0},
    {"gl32core", EGL_OPENGL_API, EGL_OPENGL_BIT, 3, 2, 1},
    {"gl33core", EGL_OPENGL_API, EGL_OPENGL_BIT, 3, 3, 1},
    {"gl40core", EGL_OPENGL_API, EGL_OPENGL_BIT, 4, 0, 1},
    {"gl41core", EGL_OPENGL_API, EGL_OPENGL_BIT, 4, 1, 1},
    {"gl43core", EGL_OPENGL_API, EGL_OPENGL_BIT, 4, 3, 1},
    {"gl45core", EGL_OPENGL_API, EGL_OPENGL_BIT, 4, 5, 1},
    {"gl21compat", EGL_OPENGL_API, EGL_OPENGL_BIT, 2, 1, 0},
};

static int count_extensions(get_stringi_fn get_stringi, get_integerv_fn get_integerv, get_string_fn get_string)
{
    int count = 0;
    if (get_stringi && get_integerv) {
        get_integerv(GL_NUM_EXTENSIONS, &count);
        if (count > 0)
            return count;
    }
    const char *list = (const char *)get_string(GL_EXTENSIONS);
    count = 0;
    for (; list && *list; list++)
        count += *list == ' ';
    return count;
}

static void probe(EGLDisplay display, const struct variant *variant)
{
    EGLConfig config;
    EGLint config_count = 0;
    const EGLint config_attribs[] = {EGL_RENDERABLE_TYPE, variant->renderable, EGL_SURFACE_TYPE, 0, EGL_NONE};
    if (!eglBindAPI(variant->api)) {
        printf("GLPROBE %s bind_failed\n", variant->name);
        return;
    }
    if (!eglChooseConfig(display, config_attribs, &config, 1, &config_count) || config_count < 1) {
        printf("GLPROBE %s no_config\n", variant->name);
        return;
    }
    EGLint context_attribs[9];
    int n = 0;
    context_attribs[n++] = EGL_CONTEXT_MAJOR_VERSION;
    context_attribs[n++] = variant->major;
    context_attribs[n++] = EGL_CONTEXT_MINOR_VERSION;
    context_attribs[n++] = variant->minor;
    if (variant->api == EGL_OPENGL_API) {
        context_attribs[n++] = EGL_CONTEXT_OPENGL_PROFILE_MASK;
        context_attribs[n++] = variant->core ? EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT : EGL_CONTEXT_OPENGL_COMPATIBILITY_PROFILE_BIT;
    }
    context_attribs[n] = EGL_NONE;
    EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, context_attribs);
    if (context == EGL_NO_CONTEXT) {
        printf("GLPROBE %s no_context egl_error=0x%x\n", variant->name, eglGetError());
        return;
    }
    if (!eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context)) {
        printf("GLPROBE %s make_current_failed egl_error=0x%x\n", variant->name, eglGetError());
        eglDestroyContext(display, context);
        return;
    }
    get_string_fn get_string = (get_string_fn)eglGetProcAddress("glGetString");
    get_stringi_fn get_stringi = (get_stringi_fn)eglGetProcAddress("glGetStringi");
    get_integerv_fn get_integerv = (get_integerv_fn)eglGetProcAddress("glGetIntegerv");
    printf("GLPROBE %s ok version=\"%s\" glsl=\"%s\" extensions=%d\n", variant->name, get_string(GL_VERSION), get_string(GL_SHADING_LANGUAGE_VERSION), count_extensions(get_stringi, get_integerv, get_string));
    if (!strcmp(variant->name, "gles2"))
        printf("GLPROBE renderer=\"%s\" vendor=\"%s\"\n", get_string(GL_RENDERER), get_string(GL_VENDOR));
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(display, context);
}

int main(void)
{
    PFNEGLGETPLATFORMDISPLAYEXTPROC get_platform_display = (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
    EGLDisplay display = get_platform_display ? get_platform_display(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL) : eglGetDisplay(EGL_DEFAULT_DISPLAY);
    EGLint major, minor;
    if (display == EGL_NO_DISPLAY || !eglInitialize(display, &major, &minor)) {
        printf("GLPROBE no_display egl_error=0x%x\n", eglGetError());
        return 1;
    }
    printf("GLPROBE egl=%d.%d vendor=\"%s\" apis=\"%s\"\n", major, minor, eglQueryString(display, EGL_VENDOR), eglQueryString(display, EGL_CLIENT_APIS));
    for (unsigned i = 0; i < sizeof(VARIANTS) / sizeof(VARIANTS[0]); i++)
        probe(display, &VARIANTS[i]);
    eglTerminate(display);
    return 0;
}
