/* SPDX-License-Identifier: GPL-2.0-only
 * OpenGL ES path: GBM buffer -> EGLImage -> FBO, exported as dma-buf; read back with gbm_bo_map and through the dma-buf.
 */
#include <fcntl.h>
#include <string.h>
#include <unistd.h>
#include <gbm.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include "gputri.h"

struct gl_state {
    int node, dmabuf;
    struct gbm_device *gbm;
    struct gbm_bo *bo;
    EGLDisplay display;
    EGLContext context;
};

static const char *vertex_source =
    "#version 300 es\n"
    "uniform vec4 position[3];\n"
    "uniform vec4 color[3];\n"
    "out vec3 v_color;\n"
    "void main() { gl_Position = vec4(position[gl_VertexID].xy, 0.0, 1.0); v_color = color[gl_VertexID].rgb; }\n";
static const char *fragment_source =
    "#version 300 es\n"
    "precision highp float;\n"
    "in vec3 v_color;\n"
    "out vec4 out_color;\n"
    "void main() { out_color = vec4(v_color, 1.0); }\n";

static int open_context(struct gl_state *s)
{
    static const EGLint context_attributes[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };

    s->gbm = gbm_create_device(s->node);
    if (!s->gbm)
        return -1;
    s->display = eglGetPlatformDisplay(EGL_PLATFORM_GBM_KHR, s->gbm, NULL);
    if (s->display == EGL_NO_DISPLAY || !eglInitialize(s->display, NULL, NULL) || !eglBindAPI(EGL_OPENGL_ES_API))
        return -1;
    s->context = eglCreateContext(s->display, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, context_attributes);
    if (s->context == EGL_NO_CONTEXT || !eglMakeCurrent(s->display, EGL_NO_SURFACE, EGL_NO_SURFACE, s->context))
        return -1;
    return 0;
}

/*
 * The renderbuffer is the GBM buffer itself, as for a Wayland client. Re-importing its own dma-buf instead would give
 * virgl a second resource object, and gbm_bo_map on the first one would then never fetch the pixels from the host.
 */
static int bind_target(struct gl_state *s)
{
    PFNEGLCREATEIMAGEKHRPROC create_image = (void *)eglGetProcAddress("eglCreateImageKHR");
    PFNGLEGLIMAGETARGETRENDERBUFFERSTORAGEOESPROC image_storage =
        (void *)eglGetProcAddress("glEGLImageTargetRenderbufferStorageOES");
    GLuint renderbuffer, framebuffer;

    s->bo = gbm_bo_create(s->gbm, SIZE, SIZE, GBM_FORMAT_ARGB8888, GBM_BO_USE_RENDERING | GBM_BO_USE_LINEAR);
    s->dmabuf = s->bo ? gbm_bo_get_fd(s->bo) : -1;
    if (s->dmabuf < 0 || !create_image || !image_storage)
        return -1;
    EGLImageKHR image = create_image(s->display, EGL_NO_CONTEXT, EGL_NATIVE_PIXMAP_KHR, (EGLClientBuffer)s->bo, NULL);
    if (image == EGL_NO_IMAGE_KHR)
        return -1;
    glGenRenderbuffers(1, &renderbuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
    image_storage(GL_RENDERBUFFER, image);
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
    return glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE ? 0 : -1;
}

static GLuint build_program(void)
{
    GLuint program = glCreateProgram();
    const GLenum kinds[2] = { GL_VERTEX_SHADER, GL_FRAGMENT_SHADER };
    const char *sources[2] = { vertex_source, fragment_source };
    GLint linked = 0;

    for (int i = 0; i < 2; i++) {
        GLuint shader = glCreateShader(kinds[i]);
        glShaderSource(shader, 1, &sources[i], NULL);
        glCompileShader(shader);
        glAttachShader(program, shader);
    }
    glLinkProgram(program);
    glGetProgramiv(program, GL_LINK_STATUS, &linked);
    return linked ? program : 0;
}

static int draw(const struct options *options)
{
    struct scene scene;
    GLuint program = build_program(), vao;

    if (!program)
        return -1;
    scene_fill(&scene, options->inject_fault);
    glUseProgram(program);
    glUniform4fv(glGetUniformLocation(program, "position"), 3, &scene.position[0][0]);
    glUniform4fv(glGetUniformLocation(program, "color"), 3, &scene.color[0][0]);
    glGenVertexArrays(1, &vao);
    glBindVertexArray(vao);
    glViewport(0, 0, SIZE, SIZE);
    glClearColor(clear_color[0], clear_color[1], clear_color[2], clear_color[3]);
    glClear(GL_COLOR_BUFFER_BIT);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    glFinish();
    return glGetError() == GL_NO_ERROR ? 0 : -1;
}

static int read_back(struct gl_state *s)
{
    uint32_t stride = 0;
    void *map_data = NULL;
    void *pixels = gbm_bo_map(s->bo, 0, 0, SIZE, SIZE, GBM_BO_TRANSFER_READ, &stride, &map_data);
    int result, mapped;

    if (!pixels) {
        FAIL("gl_readback", "gbm_bo_map errno=%d", errno);
        return RESULT_FAIL;
    }
    /* Order matters on virgl: the map fetches the host pixels the dma-buf mmap below then sees. */
    result = scene_check("gl_samples", pixels, stride);
    gbm_bo_unmap(s->bo, map_data);
    mapped = dmabuf_check("gl_dmabuf_mmap", s->dmabuf, (size_t)gbm_bo_get_stride(s->bo) * SIZE, 0,
                          gbm_bo_get_stride(s->bo));
    return mapped > result ? mapped : result;
}

static int measure(struct gl_state *s, const struct options *options)
{
    if (open_context(s) != 0) {
        FAIL("gl_context", "no GBM/EGL/GLES 3 context (egl error 0x%x)", eglGetError());
        return RESULT_NO_DEVICE;
    }
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    PASS("gl_renderer", "%s | %s", renderer, (const char *)glGetString(GL_VERSION));
    if (is_software_renderer(renderer) && !options->allow_software) {
        FAIL("gl_hardware", "software renderer, nothing measured");
        return RESULT_SOFTWARE;
    }
    if (bind_target(s) != 0) {
        FAIL("gl_dmabuf", "cannot render into a dma-buf (egl 0x%x, gl 0x%x)", eglGetError(), glGetError());
        return RESULT_FAIL;
    }
    if (draw(options) != 0) {
        FAIL("gl_draw", "gl error");
        return RESULT_FAIL;
    }
    return read_back(s);
}

int gl_run(const struct options *options)
{
    struct gl_state s = { .node = open(options->node, O_RDWR | O_CLOEXEC), .dmabuf = -1 };
    int result;

    if (s.node < 0 || device_report(options->node, s.node) != 0) {
        FAIL("gl_node", "cannot use %s: errno=%d", options->node, errno);
        return RESULT_NO_DEVICE;
    }
    result = measure(&s, options);
    if (s.display != EGL_NO_DISPLAY)
        eglTerminate(s.display);
    if (s.dmabuf >= 0)
        close(s.dmabuf);
    if (s.bo)
        gbm_bo_destroy(s.bo);
    if (s.gbm)
        gbm_device_destroy(s.gbm);
    close(s.node);
    return result;
}
