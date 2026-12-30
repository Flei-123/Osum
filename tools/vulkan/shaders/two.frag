#version 450
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 first;
layout(location = 1) out vec4 second;
void main() {
    if (uv.x + uv.y > 1.3) discard;
    first = vec4(uv, 0.3, 0.5);
    second = vec4(uv.y * 3.0 - 1.0, uv.x * 5.0, 1.0, 0.25);
}
