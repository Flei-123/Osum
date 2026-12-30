#version 450
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
// high words of (0x92345678 + x * 0x11111111) * (0x9ABCDEF0 + x * 0x07654321), read as unsigned and as signed
const uint high_unsigned[8] = uint[8](0x585F59C6u, 0x6767B076u, 0x776C7680u, 0x886DABE4u, 0x9A6B50A1u, 0xAD6564B9u, 0xC15BE82Au, 0x07CD261Eu);
const uint high_signed[8] = uint[8](0x2B6E245Eu, 0x220026DCu, 0x198E98B4u, 0x121979E6u, 0x0BA0CA71u, 0x06248A57u, 0x01A4B996u, 0xFE21582Fu);
void main() {
    int x = k.x;
    uint carry, borrow, hi, lo;
    check(uaddCarry(0xFFFFFFF8u + uint(x), 3u, carry) == uint(x) - 5u && carry == (x >= 5 ? 1u : 0u));
    check(usubBorrow(uint(x), 3u, borrow) == uint(x) - 3u && borrow == (x < 3 ? 1u : 0u));
    uint a = 0x92345678u + uint(x) * 0x11111111u, b = 0x9ABCDEF0u + uint(x) * 0x07654321u;
    umulExtended(a, b, hi, lo);
    check(hi == high_unsigned[x] && lo == a * b);
    int shi, slo;
    imulExtended(int(a), int(b), shi, slo);
    check(uint(shi) == high_signed[x] && slo == int(a) * int(b));
    uvec2 pair, over;
    pair = uaddCarry(uvec2(0xFFFFFFFFu, 1u), uvec2(uint(x), 1u), over);
    check(pair == uvec2(uint(x) - 1u, 2u) && over == uvec2(x > 0 ? 1u : 0u, 0u));
    imulExtended(k.z, -1, shi, slo);
    check(slo == 4 - x && shi == (x > 4 ? -1 : 0));
    done();
}
