#version 310 es
#extension GL_EXT_shader_framebuffer_fetch : require
precision highp float;
layout(location = 0) inout vec4 color;
layout(location = 1) inout highp uvec2 count;
layout(location = 2) inout float untouched;
layout(location = 3) out vec4 other;
void main()
{
    other = color.wzyx;
    color.rg *= 0.5;
    count += 1u;
}
