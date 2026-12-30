#version 450
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
layout(set = 0, binding = 0) uniform sampler3D image;
void main() { color = textureLod(image, vec3(uv * 1.4 - 0.2, uv.x * 0.6 + uv.y * 0.4), uv.y > 0.7 ? 1.0 : 0.0); }
