#version 450
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 o;
// The value comes out of a loop, so the pixels of a quad outside of the triangle must run the loop as well.
void main() {
    float v = 0.0;
    for (int i = 0; i < 2 + int(uv.y * 3.0); i++) v += uv.x * uv.x * 2.0 + uv.y * float(i) * 0.25;
    o = vec4(abs(dFdx(v)) * 4.0, abs(dFdy(v)) * 10.0, fwidth(uv.x * uv.y) * 20.0, 1.0);
}
