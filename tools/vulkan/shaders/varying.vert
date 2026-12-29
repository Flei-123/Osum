#version 450
layout(location = 0) in vec2 pos;
layout(location = 1) in vec2 a_uv;
layout(location = 2) in vec4 a_col;
layout(location = 0) out vec2 uv;
layout(location = 1) out vec4 col;
void main() {
    gl_Position = vec4(pos, 0.0, 1.0);
    uv = a_uv;
    col = a_col;
}
