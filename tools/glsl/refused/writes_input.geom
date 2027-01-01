#version 320 es
layout(lines) in;
layout(points, max_vertices = 1) out;
void main() { gl_in[0].gl_Position = vec4(0.0); EmitVertex(); }
