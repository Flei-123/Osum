#version 100
#extension GL_EXT_shader_framebuffer_fetch : require
#extension GL_EXT_draw_buffers : require
precision mediump float;
mediump vec4 gl_LastFragData[gl_MaxDrawBuffers];
uniform int which;
void main()
{
    gl_FragData[0] = gl_LastFragData[1] + gl_LastFragData[which];
}
