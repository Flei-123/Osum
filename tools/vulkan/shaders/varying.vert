#version 450
layout(location = 0) in vec2 pos;
layout(location = 1) in vec2 a_uv;
layout(location = 2) in vec4 a_col;
layout(location = 0) out vec2 uv;
layout(location = 1) out vec4 col;
layout(location = 2) flat out vec4 corner; // different at every vertex: only the provoking one may show
void main() {
    gl_Position = vec4(pos, 0.0, 1.0);
    uv = a_uv;
    col = a_col;
    corner = vec4(float(gl_VertexIndex) * 0.15 + 0.1, a_uv, 1.0);
}
