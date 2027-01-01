/* SPDX-License-Identifier: GPL-2.0-only */
/* tools/gles/tests/desktop.c -- what only OpenGL without ES has and the suite of Khronos does not draw with: edges and corners of triangles,
 * points of one size, arrays of doubles and of colors that start with blue, clamping of numbers that are read,
 * one color for all buffers. */
#include "check.h"

enum { SIDE = 32, RED = 0xFF0000FF, GREEN = 0xFF00FF00, NOTHING = 0xFF000000 };
enum { DOUBLES = 0x140A, BGRA = 0x80E1, LINES_ONLY = 0x1B01, CORNERS_ONLY = 0x1B00, WHOLE = 0x1B02, SIZE_FROM_SHADER = 0x8642, BIAS_LINES = 0x2A02, CLAMP_READ = 0x891C, CLIP_0 = 0x3000 };

static const char *const VERTICES = "#version 330 core\n"
    "layout(location = 0) in vec2 corner; layout(location = 1) in vec4 tint; uniform float depth; uniform float cut; out vec4 color; out float gl_ClipDistance[1];\n"
    "void main() { gl_Position = vec4(corner, depth, 1.0); gl_PointSize = 9.0; gl_ClipDistance[0] = corner.x - cut; color = tint; }\n";
static const char *const PIXELS = "#version 330 core\n"
    "in vec4 color; uniform bool by_side; out vec4 result;\n"
    "void main() { result = color; if (by_side) result = gl_FrontFacing ? vec4(0, 1, 0, 1) : vec4(1, 0, 0, 1); }\n";

static GLuint program;
static void (*polygon_mode)(GLenum, GLenum);
static void (*point_size)(float);
static void (*clamp_color)(GLenum, GLenum);

static void set(const char *name, float x) { glUniform1f(glGetUniformLocation(program, name), x); }

static int painted(int x, int y) { return pixel_at(x, y) != NOTHING; }

static int count_painted(void)
{
    static uint32_t pixels[SIDE * SIDE];
    int n = 0;
    glReadPixels(0, 0, SIDE, SIDE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    for (int i = 0; i < SIDE * SIDE; i++)
        n += pixels[i] != NOTHING;
    return n;
}

static void draw(GLenum kind, int n)
{
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    glDrawArrays(kind, 0, n);
}

static void give_corners(const void *at, size_t bytes, GLenum kind)
{
    GLuint buffer;
    glGenBuffers(1, &buffer);
    glBindBuffer(GL_ARRAY_BUFFER, buffer);
    glBufferData(GL_ARRAY_BUFFER, bytes, at, GL_STATIC_DRAW);
    glVertexAttribPointer(0, 2, kind, GL_FALSE, 0, 0);
    glEnableVertexAttribArray(0);
}

static void prepare(void)
{
    GLuint names[4];
    glGenVertexArrays(1, names);
    glBindVertexArray(names[0]);
    glGenFramebuffers(1, names);
    glBindFramebuffer(GL_FRAMEBUFFER, names[0]);
    glGenRenderbuffers(2, names);
    glBindRenderbuffer(GL_RENDERBUFFER, names[0]);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIDE, SIDE);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, names[0]);
    glBindRenderbuffer(GL_RENDERBUFFER, names[1]);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, SIDE, SIDE);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, names[1]);
    glViewport(0, 0, SIDE, SIDE);
    glClearColor(0, 0, 0, 1);
    program = program_of(VERTICES, PIXELS);
    glUseProgram(program);
    glVertexAttrib4f(1, 1, 1, 1, 1);
    set("cut", -5);
}

static void test_polygon_mode(void)
{
    static const float corners[] = {-0.71875f, -0.71875f, 0.71875f, -0.71875f, -0.71875f, 0.71875f}; /* through the middle of pixels */
    give_corners(corners, sizeof corners, GL_FLOAT);
    draw(GL_TRIANGLES, 3);
    check("a whole triangle", painted(8, 8) && count_painted() > 200);
    polygon_mode(GL_FRONT_AND_BACK, LINES_ONLY);
    draw(GL_TRIANGLES, 3);
    int n = count_painted();
    check("its edges", !painted(9, 9) && painted(12, 4) && painted(4, 12) && n > 60 && n < 90);
    glUniform1i(glGetUniformLocation(program, "by_side"), 1);
    draw(GL_TRIANGLES, 3);
    check("edges know their front", pixel_at(12, 4) == GREEN);
    glFrontFace(GL_CW);
    draw(GL_TRIANGLES, 3);
    check("... and their back", pixel_at(12, 4) == RED);
    glEnable(GL_CULL_FACE);
    draw(GL_TRIANGLES, 3);
    check("edges of a back that is left out", count_painted() == 0);
    glDisable(GL_CULL_FACE);
    glFrontFace(GL_CCW);
    glUniform1i(glGetUniformLocation(program, "by_side"), 0);
    polygon_mode(GL_FRONT_AND_BACK, CORNERS_ONLY);
    draw(GL_TRIANGLES, 3);
    check("its corners", count_painted() == 3);
    polygon_mode(GL_FRONT_AND_BACK, LINES_ONLY);
    set("cut", 0);
    glEnable(CLIP_0);
    draw(GL_TRIANGLES, 3);
    check("edges end where the shader cuts", painted(20, 4) && !painted(12, 4) && !painted(4, 12));
    glDisable(CLIP_0);
    set("cut", -5);
    polygon_mode(GL_FRONT_AND_BACK, WHOLE);
}

/* edges in front of their own triangle only win when they come closer */
static void test_bias(void)
{
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LESS);
    draw(GL_TRIANGLES, 3);
    polygon_mode(GL_FRONT_AND_BACK, LINES_ONLY);
    glPolygonOffset(0, -100);
    glVertexAttrib4f(1, 1, 0, 0, 1);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    check("edges without a bias lose", pixel_at(12, 4) != RED);
    glEnable(BIAS_LINES);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    check("edges with a bias win", pixel_at(12, 4) == RED);
    glDisable(BIAS_LINES);
    glDisable(GL_DEPTH_TEST);
    polygon_mode(GL_FRONT_AND_BACK, WHOLE);
    glVertexAttrib4f(1, 1, 1, 1, 1);
}

static void test_points(void)
{
    static const double middle[] = {0.03125, 0.03125};
    give_corners(middle, sizeof middle, DOUBLES);
    draw(GL_POINTS, 1);
    check("a point of one pixel, from doubles", count_painted() == 1 && painted(16, 16));
    point_size(5);
    draw(GL_POINTS, 1);
    check("a point of five pixels", count_painted() == 25);
    glEnable(SIZE_FROM_SHADER);
    draw(GL_POINTS, 1);
    check("a point as large as the shader says", count_painted() == 81);
    glDisable(SIZE_FROM_SHADER);
}

static void test_colors(void)
{
    static const uint8_t blue_first[] = {0, 0, 255, 255};
    GLuint buffer;
    glGenBuffers(1, &buffer);
    glBindBuffer(GL_ARRAY_BUFFER, buffer);
    glBufferData(GL_ARRAY_BUFFER, sizeof blue_first, blue_first, GL_STATIC_DRAW);
    glVertexAttribPointer(1, BGRA, GL_UNSIGNED_BYTE, GL_TRUE, 0, 0);
    glEnableVertexAttribArray(1);
    draw(GL_POINTS, 1);
    check("a color that starts with blue", pixel_at(16, 16) == RED);
    GLint size = 0;
    glGetVertexAttribiv(1, GL_VERTEX_ATTRIB_ARRAY_SIZE, &size);
    check("its size is a name", size == BGRA && glGetError() == GL_NO_ERROR);
    glVertexAttribPointer(1, BGRA, GL_UNSIGNED_BYTE, GL_FALSE, 0, 0);
    check("such colors are never whole numbers", glGetError() == GL_INVALID_OPERATION);
    glDisableVertexAttribArray(1);
}

static void test_clamping(void)
{
    GLuint name;
    float red = 0;
    glGenTextures(1, &name);
    glBindTexture(GL_TEXTURE_2D, name);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8_SNORM, 1, 1, 0, GL_RGBA, GL_BYTE, (int8_t[]){-127, 0, 0, 127});
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, name, 0);
    glReadPixels(0, 0, 1, 1, GL_RED, GL_FLOAT, &red);
    check("negative numbers are cut off", red == 0);
    clamp_color(CLAMP_READ, GL_FALSE);
    glReadPixels(0, 0, 1, 1, GL_RED, GL_FLOAT, &red);
    check("... unless the program wants them", red == -1);
}

/* without a name of its own an output goes everywhere */
static void test_old_color(void)
{
    GLuint names[2];
    glUseProgram(program_of("#version 130\nin vec2 corner; void main() { gl_Position = vec4(corner, 0.0, 1.0); }\n", "#version 130\nvoid main() { gl_FragColor = vec4(1, 0, 0, 1); }\n"));
    glGenRenderbuffers(2, names);
    for (int i = 0; i < 2; i++) {
        glBindRenderbuffer(GL_RENDERBUFFER, names[i]);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIDE, SIDE);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0 + i, GL_RENDERBUFFER, names[i]);
    }
    glDrawBuffers(2, (GLenum[]){GL_COLOR_ATTACHMENT0, GL_COLOR_ATTACHMENT1});
    draw(GL_POINTS, 1);
    int arrives = pixel_at(16, 16) == RED;
    glReadBuffer(GL_COLOR_ATTACHMENT1);
    check("gl_FragColor goes to all buffers", arrives && pixel_at(16, 16) == RED);
}

int main(void)
{
    EGLDisplay screen = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    eglInitialize(screen, NULL, NULL);
    eglBindAPI(EGL_OPENGL_API);
    EGLContext context = eglCreateContext(screen, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, (EGLint[]){EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 3, EGL_NONE});
    check("a context of OpenGL 3.3", eglMakeCurrent(screen, EGL_NO_SURFACE, EGL_NO_SURFACE, context));
    *(void **)&polygon_mode = (void *)eglGetProcAddress("glPolygonMode");
    *(void **)&point_size = (void *)eglGetProcAddress("glPointSize");
    *(void **)&clamp_color = (void *)eglGetProcAddress("glClampColor");
    prepare();
    test_polygon_mode();
    test_bias();
    test_points();
    test_colors();
    test_clamping();
    test_old_color();
    check("no call failed by surprise", glGetError() == GL_NO_ERROR);
    printf("desktop: %d failed\n", failures);
    return failures != 0;
}
