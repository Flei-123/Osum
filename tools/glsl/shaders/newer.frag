#version 310 es
// what version 3.10 brought to all shaders
precision highp float;
precision highp int;
layout(early_fragment_tests) in;
layout(location = 2) in vec4 first;
layout(location = 3) flat in ivec4 whole;
layout(location = 0) out vec4 color;
layout(binding = 3) uniform highp sampler2DMS many;
layout(binding = 4) uniform highp sampler2DShadow shade;
layout(binding = 5) uniform highp samplerCube cube;
layout(binding = 6) uniform highp isampler2DArray whole_layers;
layout(binding = 2, offset = 8) uniform atomic_uint one;
layout(binding = 2) uniform atomic_uint row[3];
layout(binding = 2, offset = 40) uniform atomic_uint;
layout(binding = 2) uniform atomic_uint late;
layout(location = 4) uniform float grid[2][3];
uniform struct { vec4 a[2][2]; } inside;
float sum(const float a[2][3]) { float s = 0.0; for (int i = 0; i < a.length(); i++) for (int j = 0; j < a[i].length(); j++) s += a[i][j]; return s; }
void main() {
    float local[][] = float[][](float[](1.0, 2.0, 3.0), float[3](4.0, 5.0, 6.0));
    float[3] turned[2];
    turned = local;
    uvec2 low, high;
    uint borrow, carry;
    int power;
    float part = frexp(first.x, power);
    umulExtended(uvec2(whole.xy), uvec2(7u), high, low);
    ivec2 signed_low, signed_high;
    imulExtended(whole.xy, whole.zw, signed_high, signed_low);
    uint bits = uaddCarry(low.x, high.x, carry) + usubBorrow(low.y, high.y, borrow) + carry + borrow;
    bits = bitfieldInsert(bitfieldReverse(bits), bitfieldExtract(bits, 3, 4), 1, 2);
    ivec4 counted = bitCount(whole) + findLSB(whole) + findMSB(whole) + findMSB(uvec4(whole)) + bitfieldExtract(whole, 1, 5);
    color = unpackUnorm4x8(packUnorm4x8(first)) + unpackSnorm4x8(packSnorm4x8(first)) + ldexp(first, counted);
    color += texelFetch(many, ivec2(1), 2) + vec4(textureSize(many), part, power);
    color += textureGather(shade, first.xy, 0.5) + textureGather(cube, first.xyz, 2) + vec4(textureGather(whole_layers, first.xyz));
    color += textureGatherOffset(shade, first.xy, 0.5, ivec2(1, -1)) + vec4(textureGatherOffset(whole_layers, first.xyz, ivec2(2), 3));
    color.x += float(atomicCounterIncrement(one) + atomicCounterIncrement(row[2]) + atomicCounter(row[whole.x & 1]) + atomicCounterDecrement(late));
    color.y += sum(grid) + sum(turned) + local[whole.x & 1][whole.y & 1] + inside.a[1][0].x + float(mix(1, 2, whole.x > 0)) + float(signed_low.x + signed_high.y);
    bvec2 which = mix(bvec2(true), bvec2(false), greaterThan(whole.xy, ivec2(0)));
    if (which.x) { color.z += float(mix(uvec2(1u), uvec2(bits), which).x); }
}
