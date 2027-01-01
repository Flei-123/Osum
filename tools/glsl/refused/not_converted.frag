#version 310 es
#extension GL_EXT_gpu_shader5 : require
precision highp float;
uniform int whole;
out vec4 color;
void main() { float x = whole; color = vec4(x); }
