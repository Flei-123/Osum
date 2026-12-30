#version 450
// for every sample on its own; the depth has to come out like that of a shader for the whole pixel
layout(location = 1) in vec4 vcol;
layout(location = 0) out vec4 o;
void main() {
    gl_SampleMask[0] = gl_SampleMaskIn[0];
    o = vec4(vcol.rgb * 0.5, 1.0);
}
