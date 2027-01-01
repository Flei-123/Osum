#version 320 es
layout(vertices = 3) out;
out highp vec4 a[];
void main() { a[(gl_InvocationID + 1) % 3] = vec4(1.0); }
