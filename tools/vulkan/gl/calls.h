/* tools/vulkan/gl/calls.h -- finds libEGL and every OpenGL function of bench.c at run time, so nothing is linked against a driver.
 * The macros put a pointer where the headers have a function. */
#define GL_CALLS(X) \
    X(glAttachShader) X(glBindBuffer) X(glBindFramebuffer) X(glBindRenderbuffer) X(glBindTexture) X(glBlendFunc) X(glBlitFramebuffer) \
    X(glBufferData) X(glCheckFramebufferStatus) X(glClear) X(glClearColor) X(glClientWaitSync) X(glCompileShader) \
    X(glCreateProgram) X(glCreateShader) X(glDeleteSync) X(glDisable) X(glDisableVertexAttribArray) X(glDrawArrays) \
    X(glDrawArraysInstanced) X(glEnable) X(glEnableVertexAttribArray) X(glFenceSync) X(glFinish) X(glFlush) \
    X(glFramebufferRenderbuffer) X(glGenBuffers) X(glGenFramebuffers) X(glGenRenderbuffers) X(glGenTextures) \
    X(glGetError) X(glGetProgramiv) X(glGetShaderiv) X(glGetString) X(glGetUniformLocation) X(glLinkProgram) \
    X(glReadPixels) X(glRenderbufferStorage) X(glRenderbufferStorageMultisample) X(glShaderSource) X(glTexImage2D) X(glTexParameteri) X(glTexSubImage2D) \
    X(glUniform4f) X(glUseProgram) X(glVertexAttribDivisor) X(glVertexAttribPointer) X(glViewport)
#define EGL_CALLS(X) \
    X(eglBindAPI) X(eglCreateContext) X(eglInitialize) X(eglMakeCurrent) X(eglGetProcAddress)

#define DECLARE(name) static __typeof__(name) *p_##name;
GL_CALLS(DECLARE)
EGL_CALLS(DECLARE)

static void *found(void *f, const char *name)
{
    if (!f) { printf("GL error no %s\n", name); exit(1); }
    return f;
}

static void load_calls(void)
{
    void *egl = dlopen("libEGL.so.1", RTLD_NOW);
    if (!egl) { printf("GL error %s\n", dlerror()); exit(1); }
#define FROM_LIBRARY(name) p_##name = found(dlsym(egl, #name), #name);
    EGL_CALLS(FROM_LIBRARY)
#define FROM_DRIVER(name) p_##name = found((void *)p_eglGetProcAddress(#name), #name);
    GL_CALLS(FROM_DRIVER)
}

#define glAttachShader p_glAttachShader
#define glBindBuffer p_glBindBuffer
#define glBindFramebuffer p_glBindFramebuffer
#define glBindRenderbuffer p_glBindRenderbuffer
#define glBindTexture p_glBindTexture
#define glBlendFunc p_glBlendFunc
#define glBlitFramebuffer p_glBlitFramebuffer
#define glBufferData p_glBufferData
#define glCheckFramebufferStatus p_glCheckFramebufferStatus
#define glClear p_glClear
#define glClearColor p_glClearColor
#define glClientWaitSync p_glClientWaitSync
#define glCompileShader p_glCompileShader
#define glCreateProgram p_glCreateProgram
#define glCreateShader p_glCreateShader
#define glDeleteSync p_glDeleteSync
#define glDisable p_glDisable
#define glDisableVertexAttribArray p_glDisableVertexAttribArray
#define glDrawArrays p_glDrawArrays
#define glDrawArraysInstanced p_glDrawArraysInstanced
#define glEnable p_glEnable
#define glEnableVertexAttribArray p_glEnableVertexAttribArray
#define glFenceSync p_glFenceSync
#define glFinish p_glFinish
#define glFlush p_glFlush
#define glFramebufferRenderbuffer p_glFramebufferRenderbuffer
#define glGenBuffers p_glGenBuffers
#define glGenFramebuffers p_glGenFramebuffers
#define glGenRenderbuffers p_glGenRenderbuffers
#define glGenTextures p_glGenTextures
#define glGetError p_glGetError
#define glGetProgramiv p_glGetProgramiv
#define glGetShaderiv p_glGetShaderiv
#define glGetString p_glGetString
#define glGetUniformLocation p_glGetUniformLocation
#define glLinkProgram p_glLinkProgram
#define glReadPixels p_glReadPixels
#define glRenderbufferStorage p_glRenderbufferStorage
#define glRenderbufferStorageMultisample p_glRenderbufferStorageMultisample
#define glShaderSource p_glShaderSource
#define glTexImage2D p_glTexImage2D
#define glTexParameteri p_glTexParameteri
#define glTexSubImage2D p_glTexSubImage2D
#define glUniform4f p_glUniform4f
#define glUseProgram p_glUseProgram
#define glVertexAttribDivisor p_glVertexAttribDivisor
#define glVertexAttribPointer p_glVertexAttribPointer
#define glViewport p_glViewport
#define eglBindAPI p_eglBindAPI
#define eglCreateContext p_eglCreateContext
#define eglInitialize p_eglInitialize
#define eglMakeCurrent p_eglMakeCurrent
#define eglGetProcAddress p_eglGetProcAddress
