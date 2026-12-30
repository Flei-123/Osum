#version 450
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
struct Inner { vec2 a; float b; };
struct Outer { int n; Inner in_[2]; mat2 m; };
layout(std140, set = 0, binding = 0) uniform U {
    vec4 a; float f[4]; mat3 m; layout(row_major) mat3x4 rm; Inner inner[2]; int ints_at_512; } u;
layout(std430, set = 0, binding = 1) buffer S { float head[128]; int tail[]; } s;
layout(push_constant) uniform P { vec3 a; float b; vec2 c[3]; } pc;
void swap(inout vec3 a, inout vec3 b) { vec3 t = a; a = b; b = t; }
float sum(Outer o) { return float(o.n) + o.in_[0].a.x + o.in_[1].b + o.m[1][0]; }
void set(inout float a[4], int i, float x) { a[i] = x; }
void main() {
    int x = k.x;
    check(u.a == vec4(0, 1, 2, 3));
    check(u.f[x & 3] == float(4 + 4 * (x & 3)));
    check(u.m[1] == vec3(24, 25, 26) && u.m[x % 3][x % 2] == float(20 + 4 * (x % 3) + x % 2));
    check(u.rm[1] == vec4(33, 37, 41, 45));
    check(u.rm[x % 3][x & 3] == float(32 + x % 3 + 4 * (x & 3)));
    check(u.inner[1].b == 54.0 && u.inner[x & 1].a.y == float(49 + 4 * (x & 1)));
    check(s.head[x * 3] == float(x * 3) && s.tail[x] == 128 + x);
    check(pc.a == vec3(0, 1, 2) && pc.b == 3.0 && pc.c[x % 3] == vec2(4 + 2 * (x % 3), 5 + 2 * (x % 3)));
    vec3 p = v.xyz, q = vec3(7.0);
    swap(p, q);
    check(p == vec3(7.0) && q == v.xyz);
    Outer o = Outer(x, Inner[2](Inner(vec2(1, 2), 3.0), Inner(vec2(4, 5), 6.0)), mat2(1, 2, 3, 4));
    check(sum(o) == float(x) + 1.0 + 6.0 + 3.0);
    o.in_[x & 1].a.y = 50.0;
    check(o.in_[1].a.y == ((x & 1) == 1 ? 50.0 : 5.0) && o.in_[0].a.y == ((x & 1) == 1 ? 2.0 : 50.0));
    float arr[4] = float[4](1, 2, 3, 4);
    set(arr, x & 3, 9.0);
    check(arr[x & 3] == 9.0 && arr[(x + 1) & 3] == float(((x + 1) & 3) + 1));
    vec4 w = vec4(1, 2, 3, 4);
    w[x & 3] += 10.0;
    check(w[x & 3] == float((x & 3) + 11) && dot(w, vec4(1)) == 20.0);
    check(v[x & 3] == ((x & 3) == 0 ? v.x : (x & 3) == 1 ? v.y : (x & 3) == 2 ? 1.0 : v.w));
    bvec3 b = lessThan(ivec3(x), ivec3(2, 4, 6));
    check(b[1] == (x < 4) && any(b) == (x < 6) && all(b) == (x < 2));
    check(s.tail.length() == 128);
    s.tail[x] = x * 7;
    check(s.tail[x] == x * 7);
    done();
}
