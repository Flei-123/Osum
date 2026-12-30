#version 450
layout(location = 0) in vec2 uv;
layout(location = 1) flat in int plane;
layout(location = 0) out vec4 color;
void main() { color = plane == 0 ? vec4(uv, 0.2, 1.0) : vec4(float(plane - 1), 0.5, 1.0, 1.0); }
