#version 300 es
precision mediump float; uniform float a; uniform vec3 k; out vec4 c;
void main() { int j = 0; float s = 0.0; for (int i = 0; i < 4; i++, j++) { int j = i; s += float(j); } mat4x2 m = mat4x2(a); mat3x4 o = outerProduct(vec4(a), k); c = vec4(m[1], o[2].xy) * s + float(j) + gl_DepthRange.far; }
