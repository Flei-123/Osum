#version 310 es
#extension GL_EXT_shader_framebuffer_fetch : require
inout vec4 color;
void main() { color *= 0.5; }
