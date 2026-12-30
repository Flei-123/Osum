#version 450
// twice around the cube, over the edges but not over the corners: there only three texels meet, and every driver mixes them its own way
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
layout(set = 0, binding = 0) uniform samplerCube image;
void main() {
    float around = uv.x * 6.28, across = fract(uv.y * 2.0) - 0.5;
    if (uv.y < 0.5) color = textureLod(image, vec3(sin(around), across, cos(around)), 0.0);
    else color = textureLod(image, vec3(cos(around), sin(around), across), 1.0);
}
