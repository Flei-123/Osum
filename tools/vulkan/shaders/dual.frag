#version 450
layout(location = 0) in vec2 uv;
layout(location = 0, index = 0) out vec4 color;
layout(location = 0, index = 1) out vec4 share;
void main() {
    color = vec4(uv, 0.7, 0.4);
    share = vec4(uv.y, 0.5, uv.x, 1.0 - uv.x);
}
