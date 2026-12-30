#version 450
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
layout(input_attachment_index = 0, set = 0, binding = 0) uniform subpassInput first;
layout(input_attachment_index = 1, set = 0, binding = 1) uniform subpassInput second;
void main() { color = uv.x < 0.5 ? subpassLoad(first) : vec4(subpassLoad(second).rg * 0.2 + 0.2, subpassLoad(first).b, 1.0); }
