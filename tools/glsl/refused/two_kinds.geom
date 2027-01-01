#version 320 es
layout(lines) in;
layout(triangles) in;
layout(points, max_vertices = 1) out;
void main() { EmitVertex(); }
