#version 320 es
layout(lines, invocations = 0) in;
layout(points, max_vertices = 1) out;
void main() { EmitVertex(); }
