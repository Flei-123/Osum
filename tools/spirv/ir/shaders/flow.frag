#version 450
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
int early(int x) {
    if (x < 2) return 10 + x;
    for (int i = 0; i < 10; i++) {
        for (int j = 0; j < 10; j++) {
            if (i * j == x) return 100 * i + j;
        }
    }
    return -1;
}
int sw(int x) {
    int a = 0;
    switch (x) {
    case 0: a = 5; break;
    case 1: a = 6; // falls through
    case 2: a += 7; break;
    case 3: if (v.x > 0.0) break; a = 99; break;
    case 4: return 77;
    default: a = -x;
    }
    return a;
}
int loop_switch(int n) {
    int s = 0;
    for (int i = 0; i < 12; i++) {
        switch (i & 3) {
        case 0: continue;
        case 1: s += 1; break;
        case 2: if (i > n) { s += 1000; break; } s += 10; continue;
        default: if (i == 11) return s * 2; s += 100;
        }
        s += 1;
    }
    return s;
}
int shared_label(int x) {
    int a = 1;
    switch (x) {
    case 1: case 3: case 6: a += 4; break;
    case 2: case 7: a += 8;
    }
    return a;
}
int spin(int n) { int i = 0; do { i += 3; if (i == 9) continue; } while (i < n); return i; }
void main() {
    int x = k.x;
    int e[8] = int[8](10, 11, 102, 103, 104, 105, 106, 107);
    check(early(x) == e[x]);
    int s[8] = int[8](5, 13, 7, 0, 77, -5, -6, -7);
    check(sw(x) == s[x]);
    int ls = 0;
    for (int i = 0; i < 11; i++) {
        if ((i & 3) == 0) continue;
        if ((i & 3) == 1) ls += 1;
        else if ((i & 3) == 2) { if (i > x) ls += 1000; else { ls += 10; continue; } }
        else ls += 100;
        ls += 1;
    }
    check(loop_switch(x) == ls * 2);
    check(shared_label(x) == (x == 1 || x == 3 || x == 6 ? 5 : x == 2 || x == 7 ? 9 : 1));
    check(spin(x) == max(3, (x + 2) / 3 * 3));
    int f = 1, g = 0;
    while (true) { if (f > x + 1) break; f *= 2; g++; }
    check(f > x + 1 && f <= 2 * (x + 1) && g > 0);
    int a = 0;
    if (x > 2) { if (x > 5) a = 3; else a = 2; } else if (x == 0) a = 1;
    check(a == (x > 5 ? 3 : x > 2 ? 2 : x == 0 ? 1 : 0));
    check((x > 3 && x < 6) == (x == 4 || x == 5));
    done();
}
