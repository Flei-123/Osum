#version 320 es
layout(lines) in;
layout(points, max_vertices = 1) out;
in highp vec4 a[3];
void main() { gl_Position = a[0]; EmitVertex(); }
