precision mediump float; struct S { sampler2D a; samplerCube b; }; uniform S s[2];
vec4 one(S x) { return texture2D(x.a, vec2(0.5)) + textureCube(x.b, vec3(1.0)); }
vec4 all(S x[2]) { return texture2D(x[1].a, vec2(0.5)) + one(x[0]); }
float sin(vec2 x, float y) { return x.x * y; }
void main() { gl_FragColor = all(s) + one(s[1]) + vec4(sin(vec2(1.0), 2.0)); }
