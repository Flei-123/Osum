#version 320 es
layout(vertices = 3) out;
patch in highp vec4 a;
void main() { gl_TessLevelInner[0] = a.x; }
