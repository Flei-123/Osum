#version 450
// the shader itself chooses which samples of a pixel get its color
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 o;
void main() {
    gl_SampleMask[0] = int(gl_FragCoord.x) & 15;
    o = vec4(uv, 0.5, 1.0);
}
