#version 450
layout(binding = 0) uniform sampler2D pictures[4];
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
void main() {
    color = vec4(0.0);
    for (int i = 0; i < 4; i++) {
        vec4 part = texture(pictures[i], uv * float(i + 1)) + texelFetch(pictures[3 - i], ivec2(uv * 32.0), 0);
        color += part * (0.05 + 0.05 * float(i));
    }
}
