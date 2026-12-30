#version 450
// seen in perspective: the third number is w
layout(location = 0) in vec3 pos;
layout(location = 1) in vec4 col;
layout(location = 0) out vec2 uv;
layout(location = 1) out vec4 vcol;
void main() {
    gl_Position = vec4(pos.xy * pos.z, 0.0, pos.z);
    uv = pos.xy;
    vcol = col;
}
