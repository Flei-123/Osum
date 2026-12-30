#version 450
// one ordinary set and one whose descriptors stand in the command buffer
layout(set = 0, binding = 0) uniform Base { vec4 v; } base;
layout(set = 1, binding = 0) uniform First { vec4 v; } first;
layout(set = 1, binding = 1) uniform Second { vec4 v; } second;
layout(set = 1, binding = 2) uniform sampler2D tex; // its sampler belongs to the layout
layout(set = 1, binding = 3) uniform Part { vec4 v; } part[2];
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 o;
void main() {
    o = base.v + first.v * 0.5 + second.v * 0.25 + texture(tex, uv) * part[0].v + part[1].v * 0.125;
}
