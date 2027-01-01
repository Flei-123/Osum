#version 320 es
layout(lines_adjacency) in;
layout(points, max_vertices = 1) out;
flat in highp int number[];
flat out highp int sum;
void main() {
    sum = number[0] + number[3];
    gl_Position = gl_in[2].gl_Position;
    EmitVertex();
}
