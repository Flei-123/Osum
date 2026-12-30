#version 450
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
layout(set = 0, binding = 0) uniform sampler2DArray image;
void main() {
    vec2 at = uv * vec2(4.0, 2.0);
    vec2 place = fract(at) * 1.6 - 0.3;
    color = textureLod(image, vec3(place, floor(at.x)), floor(at.y)) + vec4(textureSize(image, 0).z) / 32.0;
}
