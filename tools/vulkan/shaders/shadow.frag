#version 450
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
layout(set = 0, binding = 0) uniform sampler2DShadow image;
void main() {
    float lit = textureLod(image, vec3(uv, uv.x), 0.0);
    vec4 four = textureGather(image, uv, 0.45);
    color = vec4(lit, four.x * 0.5 + four.y * 0.5, four.z * 0.5 + four.w * 0.5, 1.0);
}
