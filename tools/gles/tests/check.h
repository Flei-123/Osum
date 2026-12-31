/* SPDX-License-Identifier: GPL-2.0-only */
/* tools/gles/tests/check.h -- what the test programs share: counting checks, contexts without a window, and one textured rectangle. */
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void check(const char *name, int is_right)
{
    printf("%s %s\n", is_right ? "ok  " : "FAIL", name);
    failures += !is_right;
}

#define FUNCTION(type, name) type name = (type)eglGetProcAddress(#name)

static GLuint shader_of(GLenum kind, const char *text)
{
    GLuint shader = glCreateShader(kind);
    glShaderSource(shader, 1, &text, NULL);
    glCompileShader(shader);
    GLint is_good;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &is_good);
    if (!is_good) {
        char log[1000];
        glGetShaderInfoLog(shader, sizeof log, NULL, log);
        printf("shader: %s\n", log);
    }
    return shader;
}

__attribute__((unused)) static GLuint program_of(const char *vertices, const char *pixels)
{
    GLuint program = glCreateProgram();
    glAttachShader(program, shader_of(GL_VERTEX_SHADER, vertices));
    glAttachShader(program, shader_of(GL_FRAGMENT_SHADER, pixels));
    glBindAttribLocation(program, 0, "corner");
    glLinkProgram(program);
    return program;
}

/* the whole viewport with the program at hand, which has an attribute `corner` from 0 to 1 */
__attribute__((unused)) static void fill_viewport(void)
{
    static const float corners[] = {0, 0, 1, 0, 0, 1, 1, 1};
    glBindBuffer(GL_ARRAY_BUFFER, 0);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, corners);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

static uint32_t pixel_at(int x, int y)
{
    uint32_t pixel = 0x12345678;
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, &pixel);
    return pixel;
}
