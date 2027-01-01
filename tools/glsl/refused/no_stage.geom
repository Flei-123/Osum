#version 310 es
layout(points) in;
layout(points, max_vertices = 1) out;
void main() { EmitVertex(); }
