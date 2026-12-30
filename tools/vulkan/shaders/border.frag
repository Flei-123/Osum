#version 450
layout(location = 0) in vec2 uv;
layout(set = 0, binding = 0) uniform sampler2D picture;
layout(location = 0) out vec4 o;
void main() { o = texture(picture, uv * 2.0 - 0.5); }
