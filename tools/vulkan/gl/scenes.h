/* tools/vulkan/gl/scenes.h -- the scenes of bench.c. make() prepares one, frame(n) draws picture n of it. */
static const char QUAD_VS[] = "uniform vec4 box; out vec2 at; void main() { at = vec2(gl_VertexID & 1, gl_VertexID >> 1); gl_Position = vec4(box.xy + at * box.zw, 0, 1); }";
static GLint box, tint;

static void quad(float x, float y, float w, float h)
{
    glUniform4f(box, x, y, w, h);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

static void wipe(void)
{
    glClearColor(0.1f, 0.2f, 0.3f, 1);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
}

/* layers of a window system: large textures, blended */
static void layers_make(void)
{
    const GLuint p = program(QUAD_VS, "uniform sampler2D t; in vec2 at; out vec4 c; void main() { c = texture(t, at); }");
    box = glGetUniformLocation(p, "box");
    texture(1024, noise(1024));
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
}
static void layers_frame(int n)
{
    wipe();
    for (int i = 0; i < 8; i++) quad(-1 + 0.05f * (float)i, -1, 1.6f, 1.9f);
}

/* many small draws, each with a uniform of its own */
static void many_make(void)
{
    const GLuint p = program(QUAD_VS, "uniform vec4 tint; out vec4 c; void main() { c = tint; }");
    box = glGetUniformLocation(p, "box");
    tint = glGetUniformLocation(p, "tint");
}
static void many_frame(int n)
{
    wipe();
    for (int i = 0; i < 2000; i++) {
        glUniform4f(tint, (float)(i % 7) / 7, (float)(i % 11) / 11, (float)(i % 13) / 13, 1);
        quad(-1 + (float)(i % 50) * 0.04f, -1 + (float)(i / 50) * 0.05f, 0.03f, 0.04f);
    }
}

/* a page of text: instances cut out of an atlas */
static void glyphs_make(void)
{
    enum { N = 20000 };
    static float v[N][4];
    for (int i = 0; i < N; i++) {
        v[i][0] = -1 + (float)(i % 200) * 0.01f;
        v[i][1] = -1 + (float)(i / 200) * 0.02f;
        v[i][2] = (float)(i * 7 % 32) / 32;
        v[i][3] = (float)(i * 3 % 32) / 32;
    }
    GLuint b;
    glGenBuffers(1, &b);
    glBindBuffer(GL_ARRAY_BUFFER, b);
    glBufferData(GL_ARRAY_BUFFER, sizeof v, v, GL_STATIC_DRAW);
    program("layout(location = 0) in vec4 a; out vec2 at; void main() { vec2 k = vec2(gl_VertexID & 1, gl_VertexID >> 1); at = a.zw + k / 32.0; gl_Position = vec4(a.xy + k * vec2(0.01, 0.02), 0, 1); }",
            "uniform sampler2D t; in vec2 at; out vec4 c; void main() { c = vec4(0, 0, 0, texture(t, at).r); }");
    glVertexAttribPointer(0, 4, GL_FLOAT, GL_FALSE, 16, 0);
    glVertexAttribDivisor(0, 1);
    glEnableVertexAttribArray(0);
    texture(1024, noise(1024));
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
}
static void glyphs_frame(int n)
{
    wipe();
    glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, 20000);
}

/* a lit surface of 180000 triangles with a depth buffer */
static void mesh_make(void)
{
    glDisableVertexAttribArray(0);
    program("out vec3 way; void main() { int cell = gl_VertexID / 6, k = gl_VertexID % 6; ivec2 c = ivec2(cell % 300, cell / 300) + ivec2(k == 1 || k == 2 || k == 4, k == 2 || k == 4 || k == 5);"
            " vec2 p = vec2(c) / 150.0 - 1.0; float z = sin(p.x * 9.0) * cos(p.y * 9.0) * 0.3; way = vec3(cos(p.x * 9.0), sin(p.y * 9.0), 1); gl_Position = vec4(p.x, p.y * 0.7 + z, p.y * 0.5, 1); }",
            "in vec3 way; out vec4 c; void main() { c = vec4(vec3(max(dot(normalize(way), normalize(vec3(1, 2, 3))), 0.1)), 1); }");
    glEnable(GL_DEPTH_TEST);
}
static void mesh_frame(int n)
{
    wipe();
    glDrawArrays(GL_TRIANGLES, 0, 300 * 100 * 6);
}

/* a blur over the whole screen: 25 texture reads per pixel */
static void blur_make(void)
{
    const GLuint p = program(QUAD_VS, "uniform sampler2D t; in vec2 at; out vec4 c; void main() { vec4 s = vec4(0); for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) s += texture(t, at + vec2(x, y) / 1024.0); c = s / 25.0; }");
    box = glGetUniformLocation(p, "box");
    texture(1024, noise(1024));
}
static void blur_frame(int n) { quad(-1, -1, 2, 2); }

/* a video or a page drawn by the CPU: a new texture every frame */
static uint32_t *fresh;
static void upload_make(void)
{
    layers_make();
    fresh = noise(1024);
}
static void upload_frame(int n)
{
    fresh[n % 1024] = 0xFFFFFFFFu;
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 1024, 1024, GL_RGBA, GL_UNSIGNED_BYTE, fresh);
    quad(-1, -1, 2, 2);
}

/* One quad a frame on top of what is there, nothing but a uniform changes: the frame after a flush must not be lost. */
static void trail_make(void)
{
    many_make();
    wipe();
}
static void trail_frame(int n)
{
    glUniform4f(tint, 1, (float)n / 10, 0, 1);
    quad(-1 + (float)n * 0.2f, -0.5f, 0.1f, 1);
}

/* the mesh and the layers with four samples per pixel, mixed into the screen at the end */
static GLuint smooth;
static void smooth_target(void)
{
    if (!smooth) smooth = target(4);
    glBindFramebuffer(GL_FRAMEBUFFER, screen);
}
static void smoothly(void (*frame)(int), int n)
{
    glBindFramebuffer(GL_FRAMEBUFFER, smooth);
    frame(n);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, screen);
    glBlitFramebuffer(0, 0, W, H, 0, 0, W, H, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    glBindFramebuffer(GL_FRAMEBUFFER, screen);
}
static void smesh_make(void) { mesh_make(); smooth_target(); }
static void smesh_frame(int n) { smoothly(mesh_frame, n); }
static void slayers_make(void) { layers_make(); smooth_target(); }
static void slayers_frame(int n) { smoothly(layers_frame, n); }

static const Scene SCENES[] = {
    { "layers", layers_make, layers_frame, 0 }, { "many", many_make, many_frame, 0 }, { "glyphs", glyphs_make, glyphs_frame, 0 },
    { "mesh", mesh_make, mesh_frame, 0 }, { "blur", blur_make, blur_frame, 0 }, { "upload", upload_make, upload_frame, 0 },
    { "smesh", smesh_make, smesh_frame, 0 }, { "slayers", slayers_make, slayers_frame, 0 },
    { "trail", trail_make, trail_frame, 1 },
};
