#version 320 es
layout(triangles) in;
in highp vec4 a;
void main() { gl_Position = a; }
