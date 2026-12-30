#version 450
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
// run.fi sets 10 to -7, 11 to 2.5, 12 to true and 13 to 6; 20 to 22 keep the value written here
layout(constant_id = 10) const int A = 1;
layout(constant_id = 11) const float B = 1.0;
layout(constant_id = 12) const bool C = false;
layout(constant_id = 13) const uint D = 1u;
layout(constant_id = 20) const int KEPT = 5;
layout(constant_id = 21) const float KEPT_FLOAT = 0.75;
layout(constant_id = 22) const bool KEPT_BOOL = true;
const int SUM = A * 3 + KEPT;
const int QUOTIENT = A / 2;
const uint BITS = (D << 3) | (D >> 1) ^ 1u;
const uint REST = 100u % D;
const int CHOICE = C ? A : KEPT;
const bool BOTH = C && KEPT_BOOL && A < 0 && D >= 6u;
const bool NEITHER = !C || A > KEPT || A != -7;
const ivec3 PACK = ivec3(A, KEPT, SUM);
const int MEMBER = PACK.y + PACK.z;
const uint CAST = uint(A);
const uint FLIPPED = ~D;
const int NEGATED = -A;
const int MODULO = A % 4; // the sign follows the divisor
void main()
{
    int x = k.x, zero = x - k.x; // zero keeps glslang from folding the comparisons into the constants
    check(A + zero == -7 && B + float(zero) == 2.5 && (C ? 1 : zero) == 1 && D + zero == 6u);
    check(KEPT + zero == 5 && KEPT_FLOAT + float(zero) == 0.75 && (KEPT_BOOL ? 1 : zero) == 1);
    check(SUM + zero == -16 && QUOTIENT + zero == -3);
    check(BITS + zero == 50u && REST + zero == 4u && MODULO + zero == 1);
    check(CHOICE + zero == -7 && (BOTH ? 1 : zero) == 1 && (NEITHER ? 1 : zero) == 0);
    check(PACK + zero == ivec3(-7, 5, -16) && MEMBER + zero == -11);
    check(CAST + zero == 0xFFFFFFF9u && FLIPPED + zero == 0xFFFFFFF9u && NEGATED + zero == 7);
    float table[D];
    for (int i = 0; i < int(D); i++) table[i] = float(i * x) * B;
    check(table[x % 6] == float(x % 6 * x) * 2.5);
    done();
}
