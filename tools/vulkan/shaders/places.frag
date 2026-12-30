#version 450
// inputs at other places in the pixel; waves make small steps visible
layout(location = 0) in vec2 uv;
layout(location = 1) sample in vec4 vcol;
layout(location = 0) out vec4 o;
float wave(float x) { return sin(x * 15.0) * 0.5 + 0.5; }
void main() {
    vec2 other = interpolateAtSample(uv, 2), moved = interpolateAtOffset(uv, vec2(0.4375, -0.375));
    o = vec4(wave(other.x + moved.y), wave(vcol.r + vcol.g), float(gl_SampleID) * 0.25 + gl_SamplePosition.x * 0.2, wave(fract(gl_FragCoord.y) * 0.1));
}
