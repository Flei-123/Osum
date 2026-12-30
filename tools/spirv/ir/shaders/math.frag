#version 450
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
void main() {
    float f = float(k.x);
    float t = f * 0.25 - 0.9;
    mat3 m = mat3(2, 1, 0, 0, 3, 1, 1, 0, f + 1.0);
    vec3 a = vec3(1, 2, 3);
    check(m * a == vec3(5, 7, 2.0 + 3.0 * (f + 1.0)) && a * m == vec3(4, 9, 1.0 + 3.0 * (f + 1.0)));
    mat3 one = inverse(m) * m;
    check(near(one[0].x, 1.0) && near(one[1].x, 0.0) && near(one[2].z, 1.0) && near(one[2].y, 0.0));
    mat4 m4 = mat4(1, 2, 0, 1, 0, 1, 3, 0, 2, 0, 1, 1, 0, 1, 0, 2);
    check(near(determinant(m4), 23.0) && near((inverse(m4) * m4)[2][2], 1.0) && near((inverse(m4) * m4)[1][3], 0.0));
    check(transpose(mat2x3(1, 2, 3, 4, 5, 6)) == mat3x2(1, 4, 2, 5, 3, 6));
    check(outerProduct(vec2(1, 2), vec3(3, 4, 5)) == mat3x2(3, 6, 4, 8, 5, 10));
    check(mat2(1, 2, 3, 4) * mat2(5, 6, 7, 8) == mat2(23, 34, 31, 46));
    check(cross(vec3(1, 2, 3), vec3(4, 5, 6)) == vec3(-3, 6, -3));
    check(near(length(normalize(vec3(f + 1.0, 2, 3))), 1.0) && distance(vec2(3, 0), vec2(0, 4)) == 5.0);
    check(reflect(vec2(1, -1), vec2(0, 1)) == vec2(1, 1) && refract(vec2(0, -1), vec2(0, 1), 0.5) == vec2(0, -1));
    check(faceforward(vec2(1, 2), vec2(0, -1), vec2(0, 1)) == vec2(1, 2));
    check(near(sin(t) * sin(t) + cos(t) * cos(t), 1.0) && near(tan(t), sin(t) / cos(t)));
    check(near(sin(asin(t)), t) && near(cos(acos(t)), t) && near(tan(atan(t)), t) && near(atan(-1.0, -1.0), -2.35619449));
    check(near(sinh(t), 0.5 * (exp(t) - exp(-t))) && near(asinh(sinh(t)), t) && near(acosh(cosh(f)), f) && near(atanh(tanh(t)), t));
    check(near(exp2(f), float(1 << k.x)) && near(log2(exp2(t)), t) && near(log(exp(t)), t) && near(pow(2.0, t), exp2(t)));
    check(near(sqrt(f) * sqrt(f), f) && near(inversesqrt(f + 1.0), 1.0 / sqrt(f + 1.0)));
    check(mix(2.0, 4.0, 0.25) == 2.5 && step(2.0, f) == (f >= 2.0 ? 1.0 : 0.0) && smoothstep(0.0, 8.0, 4.0) == 0.5);
    check(floor(-1.5) == -2.0 && ceil(v.x) == f + 1.0 && trunc(-v.x) == -f && fract(v.x) == 0.5 && roundEven(v.x) == 2.0 * floor((f + 1.0) / 2.0));
    check(sign(t) == (t < 0.0 ? -1.0 : 1.0) && sign(k.z) == (k.x < 4 ? -1 : k.x == 4 ? 0 : 1) && abs(k.z) == max(k.z, -k.z));
    check(mod(-f, 3.0) == float((9 - k.x) % 3) && near(degrees(radians(t)), t));
    check(k.z / 3 == (k.x == 0 || k.x == 1 ? -1 : k.x == 7 ? 1 : 0) && k.w % 7 == k.w - 7 * (k.w / 7));
    check(uint(k.z) / 2u == (uint(k.z) >> 1) && (k.z >> 1) == int(floor(float(k.z) / 2.0)));
    check(bitCount(k.x * 0x11) == 2 * bitCount(k.x) && bitfieldReverse(1 << k.x) == (1 << (31 - k.x)));
    check(findLSB(8 << k.x) == 3 + k.x && findMSB(uint(k.x)) == (k.x == 0 ? -1 : k.x < 2 ? 0 : k.x < 4 ? 1 : 2) && findMSB(-1) == -1 && findMSB(0x01FFFFFF) == 24 && findMSB(-256) == 7);
    check(bitfieldExtract(0xF0, 4, 4) == -1 && bitfieldExtract(0xF0u, 4, k.x) == uint(15 & ((1 << k.x) - 1)) && bitfieldInsert(0, -1, 0, 32) == -1 && bitfieldInsert(0xFF, 0, 2, 3) == 0xE3);
    check(floatBitsToInt(1.0) == 0x3F800000 && uintBitsToFloat(0x40000000u) == 2.0);
    check(packUnorm4x8(vec4(0, 1, 0.5, 2)) == 0xFF80FF00u && unpackUnorm4x8(0xFF80FF00u).yw == vec2(1) && packSnorm2x16(vec2(-1, 1)) == 0x7FFF8001u && unpackSnorm4x8(0x80u).x == -1.0 && unpackSnorm2x16(0x7FFF8001u) == vec2(-1, 1));
    check(packHalf2x16(vec2(1.0, -2.0)) == 0xC0003C00u && packHalf2x16(vec2(65504.0, 1e6)) == 0x7C007BFFu && packHalf2x16(vec2(5.9604645e-8, 0.0)) == 1u && packHalf2x16(vec2(1.00048828125, 1.00146484375)) == 0x3C023C00u);
    check(unpackHalf2x16(0xC0003C01u) == vec2(1.0009765625, -2.0) && unpackHalf2x16(0x7C000001u).x == 5.960464477539063e-8 && isinf(unpackHalf2x16(0x7C000001u).y));
    int e; float s = frexp(f * 3.0, e);
    check(ldexp(v.z * 8.0, -400 + k.x) == 0.0 && ldexp(ldexp(v.z, -120), 240) == ldexp(1.0, 120));
    check(ldexp(s, e) == f * 3.0 && (k.x == 0 || s >= 0.5 && s < 1.0));
    float w; float fr = modf(-v.x, w);
    check(fr == -0.5 && w == -f);
    done();
}
