#version 450
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;
void main() {
    color = vec4(uv, 0.9, 1.0);
    gl_SampleMask[0] = (int(gl_FragCoord.x) + 2 * int(gl_FragCoord.y)) % 5 == 0 ? 0 : 1;
}
