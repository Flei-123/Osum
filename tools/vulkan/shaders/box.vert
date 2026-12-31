#version 450
// a rectangle whose place is a uniform of the draw
layout(set = 0, binding = 0) uniform Box { vec4 at; } box;
void main() {
    vec2 corner = vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1);
    gl_Position = vec4(box.at.xy + corner * box.at.zw, 0.0, 1.0);
}
