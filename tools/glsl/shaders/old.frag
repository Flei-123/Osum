#extension GL_OES_standard_derivatives : enable
#define TWICE(x) ((x) + (x))
precision mediump float;
varying vec2 v; uniform sampler2D t; uniform samplerCube c; uniform vec4 tint;
void main() {
    if (v.x < 0.1) discard;
#if defined(GL_ES) && __VERSION__ == 100
    gl_FragData[0] = texture2D(t, v) * tint + textureCube(c, vec3(v, TWICE(0.5))) + vec4(dFdx(v), fwidth(v));
#endif
}
