#version 300 es
void main() { const int a[2] = int[2](1, 2); gl_Position = vec4(a[2]); }
